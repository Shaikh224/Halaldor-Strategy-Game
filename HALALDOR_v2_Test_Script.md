# HALALDOR — Automated 8-Player Simulation Script

This is a standalone deliverable for Phase 12. Claude Code builds this as `scripts/simulate-week.ts`, run with `npx tsx scripts/simulate-week.ts` against the real database with `season_config.season_number = 0`.

It scripts all 8 real player accounts through a full week's worth of actions via direct Supabase client calls (same Edge Functions the real UI hits — this is not a mock, it exercises the actual backend), then asserts expected state after each step. It replaces manual clicking for every mechanical check; a human pass is still needed afterward for feel/pacing/fun (see the note at the end).

---

## Setup

```typescript
// scripts/simulate-week.ts
import { createClient } from '@supabase/supabase-js';

const supabase = createClient(process.env.SUPABASE_URL!, process.env.SUPABASE_SERVICE_ROLE_KEY!);
// Service role bypasses RLS for setup/assertions only — actual player actions below
// should go through each player's own authenticated client to get real RLS behavior.

const PLAYER_EMAILS = [
  'p1@test.halaldor', 'p2@test.halaldor', 'p3@test.halaldor', 'p4@test.halaldor',
  'p5@test.halaldor', 'p6@test.halaldor', 'p7@test.halaldor', 'p8@test.halaldor',
];

let players: { id: string; client: ReturnType<typeof createClient> }[] = [];

async function assert(condition: boolean, message: string) {
  if (!condition) {
    console.error(`❌ FAIL: ${message}`);
    process.exitCode = 1;
  } else {
    console.log(`✅ PASS: ${message}`);
  }
}

async function setup() {
  // Set season to 0 (test mode) — refuse to run if season_number isn't already 0,
  // as a safety check against accidentally running this against a live season.
  const { data: season } = await supabase.from('season_config').select('season_number').single();
  if (season?.season_number !== 0) {
    throw new Error('Refusing to run: season_config.season_number must be 0 before simulating. Set it manually first.');
  }

  // Sign in as each of the 8 pre-created test accounts, get an authenticated client per player
  for (const email of PLAYER_EMAILS) {
    const client = createClient(process.env.SUPABASE_URL!, process.env.SUPABASE_ANON_KEY!);
    const { data, error } = await client.auth.signInWithPassword({ email, password: process.env.TEST_PLAYER_PASSWORD! });
    if (error) throw error;
    const { data: playerRow } = await client.from('players').select('id').eq('auth_user_id', data.user!.id).single();
    players.push({ id: playerRow!.id, client });
  }
  console.log(`Signed in ${players.length} test players.`);
}
```

---

## Step 1 — Onboarding Verification

```typescript
async function verifyOnboarding() {
  for (const p of players) {
    const { data: player } = await supabase.from('players').select('*').eq('id', p.id).single();
    await assert(player.coins === 1000, `Player ${p.id} starts with 1000 Coins`);
    await assert(player.influence === 100, `Player ${p.id} starts with 100 Influence`);
    await assert(player.credibility === 100, `Player ${p.id} starts with 100 Credibility`);
    await assert(player.evidence === 3, `Player ${p.id} starts with 3 Evidence`);
    await assert(player.ap_remaining_today === 8, `Player ${p.id} starts with 8 AP`);

    const { data: stock } = await supabase.from('stocks').select('*').eq('player_id', p.id).single();
    await assert(stock.price == 100.00 && stock.shares_outstanding === 100, `Player ${p.id} stock is 100.00 / 100 shares`);

    const { data: holding } = await supabase.from('shareholdings')
      .select('*').eq('holder_id', p.id).eq('stock_player_id', p.id).single();
    await assert(holding.shares === 100, `Player ${p.id} owns 100% of own stock (IPO rule)`);
  }
}
```

---

## Step 2 — AP Economy + Active Window

```typescript
async function testAPEconomy() {
  const p1 = players[0];

  // Confirm outside-window actions are blocked (run this check only if the test clock is outside 18:00-23:59;
  // in practice, override the active-window check via a test-only config flag so this can run at any hour)
  await supabase.from('game_config').upsert({ key: 'test_force_window_open', value: true });

  // Spend down to 0 AP: 8 single-AP trades in a row
  for (let i = 0; i < 8; i++) {
    const { error } = await p1.client.rpc('execute_trade', {
      stock_player_id: players[1].id, shares: 1, side: 'buy',
    });
    await assert(!error, `Trade ${i + 1}/8 succeeds while AP available`);
  }

  const { data: depleted } = await supabase.from('players').select('ap_remaining_today').eq('id', p1.id).single();
  await assert(depleted.ap_remaining_today === 0, 'Player AP is 0 after spending all 8');

  // 9th trade should be blocked
  const { error: blockedError } = await p1.client.rpc('execute_trade', {
    stock_player_id: players[1].id, shares: 1, side: 'buy',
  });
  await assert(!!blockedError, 'Trade blocked once AP is depleted');

  // Simulate daily reset (call the actual scheduled function directly, not wait for the real clock)
  await supabase.functions.invoke('daily-ap-reset');
  const { data: reset } = await supabase.from('players').select('ap_remaining_today').eq('id', p1.id).single();
  await assert(reset.ap_remaining_today === 8, 'AP resets to 8 after daily reset job runs');
}
```

---

## Step 3 — Race Condition Test (Concurrent Trades)

```typescript
async function testRaceCondition() {
  const [buyer1, buyer2] = [players[2], players[3]];
  const targetStock = players[4].id;

  // Fire two trades for the same stock at the exact same time
  const [result1, result2] = await Promise.all([
    buyer1.client.rpc('execute_trade', { stock_player_id: targetStock, shares: 5, side: 'buy' }),
    buyer2.client.rpc('execute_trade', { stock_player_id: targetStock, shares: 5, side: 'buy' }),
  ]);

  await assert(!result1.error && !result2.error, 'Both concurrent trades complete without error');

  // Verify final share count is exactly consistent — no lost update
  const { data: stock } = await supabase.from('stocks').select('shares_outstanding').eq('player_id', targetStock).single();
  const { data: holdings } = await supabase.from('shareholdings').select('shares').eq('stock_player_id', targetStock);
  const totalHeld = holdings!.reduce((sum, h) => sum + h.shares, 0);
  await assert(totalHeld === stock!.shares_outstanding, 'Total shares held equals shares outstanding after concurrent trades — no race condition data loss');
}
```

---

## Step 4 — Rank-Based Friction Fee

```typescript
async function testFrictionFee() {
  // Force known ranks via a direct index_snapshots insert (bypassing the real daily calc for a controlled test)
  await supabase.from('index_snapshots').insert([
    { player_id: players[0].id, week: 0, day: new Date().toISOString().slice(0, 10), raw_score: 100, rank: 1, up_factors: [], down_factors: [] },
    { player_id: players[7].id, week: 0, day: new Date().toISOString().slice(0, 10), raw_score: 10, rank: 8, up_factors: [], down_factors: [] },
  ]);

  const { error: e1 } = await players[0].client.rpc('execute_trade', { stock_player_id: players[1].id, shares: 1, side: 'buy' });
  const { error: e2 } = await players[7].client.rpc('execute_trade', { stock_player_id: players[1].id, shares: 1, side: 'buy' });

  const { data: trades } = await supabase.from('trades')
    .select('buyer_id, fee_pct_applied').in('buyer_id', [players[0].id, players[7].id])
    .order('executed_at', { ascending: false }).limit(2);

  const rank1Fee = trades!.find(t => t.buyer_id === players[0].id)?.fee_pct_applied;
  const rank8Fee = trades!.find(t => t.buyer_id === players[7].id)?.fee_pct_applied;
  await assert(rank1Fee! > rank8Fee!, `Rank 1 trade fee (${rank1Fee}%) is higher than Rank 8 fee (${rank8Fee}%)`);
}
```

---

## Step 5 — Institutions: Sealed Lobbying

```typescript
async function testSealedLobbying() {
  const bidders = players.slice(0, 4);
  const bids = [50, 30, 70, 20]; // players 0-3 bid these amounts on 'finance'

  for (let i = 0; i < bidders.length; i++) {
    await bidders[i].client.from('lobby_bids').insert({
      week: 1, institution: 'finance', bidder_id: bidders[i].id, influence_bid: bids[i],
    });
  }

  // Player 1 should NOT be able to see player 3's bid before reveal (RLS check)
  const { data: hiddenBids } = await bidders[0].client.from('lobby_bids').select('*').eq('week', 1).eq('institution', 'finance');
  await assert(hiddenBids!.length === 1, "Sealed lobbying: player can only see their own bid before reveal");

  // Close lobbying (call the real scheduled function)
  await supabase.functions.invoke('close-weekly-lobbying', { body: { week: 1 } });

  const { data: winner } = await supabase.from('institution_terms').select('holder_id').eq('week', 1).eq('institution', 'finance').single();
  await assert(winner!.holder_id === bidders[2].id, 'Highest bidder (70 Influence) wins the Finance seat');
}
```

---

## Step 6 — Council Election (Public Vote)

```typescript
async function testCouncilElection() {
  // All 8 players vote — players 0 and 1 get the most votes
  const votes = [0, 0, 0, 1, 1, 1, 1, 0]; // index into `players` each voter picks
  for (let i = 0; i < players.length; i++) {
    await players[i].client.from('council_ballots').insert({
      week: 1, voter_id: players[i].id, candidate_id: players[votes[i]].id,
    });
  }

  // Confirm ballots are publicly visible in real time (not sealed like institution bids)
  const { data: visibleBallots } = await players[2].client.from('council_ballots').select('*').eq('week', 1);
  await assert(visibleBallots!.length === 8, 'Council ballots are publicly visible to all players in real time');

  await supabase.functions.invoke('close-council-election', { body: { week: 1 } });

  const { data: seats } = await supabase.from('council_terms').select('holder_id').eq('week', 1);
  const winnerIds = seats!.map(s => s.holder_id);
  await assert(winnerIds.includes(players[0].id) && winnerIds.includes(players[1].id), 'Top 2 vote-getters win Council seats');
}
```

---

## Step 7 — Council Laws (the big one)

```typescript
async function testCouncilLaws() {
  const [council1, council2] = players.filter(p => /* whoever won council above */ true).slice(0, 2);
  const target = players[5];

  // 7a: Propose without co-sign — should lapse
  const { data: proposal } = await council1.client.from('council_laws').insert({
    week: 1, law_key: 'jail', target_id: target.id, proposed_by: council1.id,
    cosign_deadline: new Date(Date.now() - 1000).toISOString(), // deadline already passed, for test speed
  }).select().single();

  await supabase.functions.invoke('sweep-lapsed-laws');
  const { data: lapsed } = await supabase.from('council_laws').select('status').eq('id', proposal!.id).single();
  await assert(lapsed!.status === 'lapsed', 'Uncosigned law proposal lapses after deadline');

  // 7b: Propose and co-sign Jail — should activate and create a modifier
  const { data: jailProposal } = await council1.client.from('council_laws').insert({
    week: 1, law_key: 'jail', target_id: target.id, proposed_by: council1.id,
    cosign_deadline: new Date(Date.now() + 3600_000).toISOString(),
  }).select().single();

  await council2.client.from('council_laws').update({
    cosigned_by: council2.id, status: 'enacted', enacted_at: new Date().toISOString(),
  }).eq('id', jailProposal!.id);

  await supabase.functions.invoke('apply-enacted-law', { body: { law_id: jailProposal!.id } });

  const { data: modifier } = await supabase.from('modifiers')
    .select('*').eq('target_id', target.id).eq('modifier_type', 'council_law').single();
  await assert(!!modifier, 'Enacting Jail creates a modifier row targeting the jailed player');

  // 7c: Jailed player should be blocked from trade, lobby, rumor-publish, artifact-use
  const { error: tradeBlocked } = await target.client.rpc('execute_trade', { stock_player_id: players[0].id, shares: 1, side: 'buy' });
  await assert(!!tradeBlocked, 'Jailed player is blocked from trading');

  const { error: lobbyBlocked } = await target.client.from('lobby_bids').insert({ week: 1, institution: 'media', bidder_id: target.id, influence_bid: 10 });
  await assert(!!lobbyBlocked, 'Jailed player is blocked from lobbying');

  const { error: rumorBlocked } = await target.client.rpc('publish_rumor', { target_id: players[0].id, content: 'test', claimed_evidence_level: 'low' });
  await assert(!!rumorBlocked, 'Jailed player is blocked from publishing rumors');

  // 7d: Anti-pile-on — same target, next week, should be blocked
  const { error: pileOnBlocked } = await council1.client.from('council_laws').insert({
    week: 2, law_key: 'gag_order', target_id: target.id, proposed_by: council1.id,
    cosign_deadline: new Date(Date.now() + 3600_000).toISOString(),
  });
  await assert(!!pileOnBlocked, 'Anti-pile-on rule blocks a second Law against the same target the following week');

  // 7e: Martial Law requires a community vote, not just co-sign
  const { data: martialProposal } = await council1.client.from('council_laws').insert({
    week: 1, law_key: 'martial_law', proposed_by: council1.id,
    cosign_deadline: new Date(Date.now() + 3600_000).toISOString(),
  }).select().single();
  await council2.client.from('council_laws').update({ cosigned_by: council2.id }).eq('id', martialProposal!.id);

  const { data: stillProposed } = await supabase.from('council_laws').select('status, community_vote_id').eq('id', martialProposal!.id).single();
  await assert(stillProposed!.status !== 'enacted' && !!stillProposed!.community_vote_id, 'Martial Law does not enact on co-sign alone — opens a community vote first');
}
```

---

## Step 8 — Rumors (Delayed Resolution)

```typescript
async function testRumorDelay() {
  const publisher = players[0];
  const { data: rumor } = await publisher.client.rpc('publish_rumor', {
    target_id: players[1].id, content: 'Test rumor for simulation', claimed_evidence_level: 'medium',
  });

  const { data: freshRumor } = await supabase.from('rumors').select('*').eq('id', rumor.id).single();
  await assert(freshRumor!.system_classification === null, 'Rumor has no classification immediately after publishing');
  await assert(!freshRumor!.resolved, 'Rumor is not resolved at publish time');

  // Force resolves_at into the past, then trigger the resolution sweep
  await supabase.from('rumors').update({ resolves_at: new Date(Date.now() - 1000).toISOString() }).eq('id', rumor.id);
  await supabase.functions.invoke('resolve-due-rumors');

  const { data: resolvedRumor } = await supabase.from('rumors').select('*').eq('id', rumor.id).single();
  await assert(resolvedRumor!.resolved && !!resolvedRumor!.system_classification, 'Rumor resolves with a classification after the sweep runs');
}
```

---

## Step 9 — Investigations (Both Outcomes)

```typescript
async function testInvestigations() {
  // Success case
  const { data: successInv } = await players[0].client.rpc('open_investigation', {
    target_id: players[1].id, investigation_type: 'insider_trading',
  });
  await supabase.from('investigations').update({ status: 'resolved_success' }).eq('id', successInv.id);
  await supabase.functions.invoke('apply-investigation-resolution', { body: { investigation_id: successInv.id } });

  const { data: investigatorAfter } = await supabase.from('players').select('evidence, credibility').eq('id', players[0].id).single();
  await assert(investigatorAfter!.credibility > 100, 'Successful investigation boosts investigator Credibility above baseline');

  // Failure case
  const { data: failInv } = await players[2].client.rpc('open_investigation', {
    target_id: players[3].id, investigation_type: 'market_manipulation',
  });
  await supabase.from('investigations').update({ status: 'resolved_fail' }).eq('id', failInv.id);
  await supabase.functions.invoke('apply-investigation-resolution', { body: { investigation_id: failInv.id } });

  const { data: investigatorFailAfter } = await supabase.from('players').select('credibility').eq('id', players[2].id).single();
  await assert(investigatorFailAfter!.credibility < 100, 'Failed investigation drops investigator Credibility below baseline');
}
```

---

## Step 10 — Contracts (Counter + Breach)

```typescript
async function testContracts() {
  const offerer = players[0];
  const recipient = players[1];

  const { data: contract } = await offerer.client.from('trade_contracts').insert({
    offerer_id: offerer.id, recipient_id: recipient.id,
    contract_json: { gives: [{ type: 'coins', amount: 50 }], receives: [{ type: 'shares', player_id: recipient.id, amount: 5 }] },
    message: 'Test proposal', deadline: new Date(Date.now() + 1000).toISOString(),
  }).select().single();

  // Counter flow
  await recipient.client.from('trade_contracts').update({ status: 'countered' }).eq('id', contract!.id);
  const { data: counter } = await recipient.client.from('trade_contracts').insert({
    offerer_id: recipient.id, recipient_id: offerer.id,
    contract_json: { gives: [{ type: 'shares', player_id: recipient.id, amount: 5 }], receives: [{ type: 'coins', amount: 70 }] },
    message: 'Counter: 70 not 50', deadline: new Date(Date.now() + 3600_000).toISOString(),
  }).select().single();
  await offerer.client.from('trade_contracts').update({ countered_by: counter!.id }).eq('id', contract!.id);

  const { data: original } = await supabase.from('trade_contracts').select('status, countered_by').eq('id', contract!.id).single();
  await assert(original!.status === 'countered' && original!.countered_by === counter!.id, 'Counter flow correctly links original to the new proposal');

  // Breach flow: accept a contract, let its deadline pass unfulfilled, sweep
  const { data: breachTest } = await offerer.client.from('trade_contracts').insert({
    offerer_id: offerer.id, recipient_id: players[6].id,
    contract_json: { gives: [{ type: 'coins', amount: 10 }], receives: [{ type: 'coins', amount: 10 }] },
    deadline: new Date(Date.now() - 1000).toISOString(), status: 'accepted',
  }).select().single();

  await supabase.functions.invoke('sweep-breached-contracts');
  const { data: breached } = await supabase.from('trade_contracts').select('status').eq('id', breachTest!.id).single();
  await assert(breached!.status === 'breached', 'Unfulfilled accepted contract past deadline auto-breaches');

  const { data: breachEvent } = await supabase.from('game_events').select('*').eq('event_type', 'contract_breached').order('created_at', { ascending: false }).limit(1);
  await assert(breachEvent!.length > 0, 'Contract breach publishes a public game_event');
}
```

---

## Step 11 — Newspaper (Gemini Drafts + Media Pick)

```typescript
async function testNewspaper() {
  await supabase.functions.invoke('generate-halaldor-times-drafts', { body: { week: 1 } });
  const { data: draft } = await supabase.from('halaldor_times_drafts').select('*').eq('week', 1).single();
  await assert(draft!.breaking_news_options?.length === 3, 'Gemini generates exactly 3 breaking news options');
  await assert(draft!.status === 'pending_media', 'Draft status is pending_media before Media Chief picks');

  const mediaHolder = players.find(p => true); // whoever holds Media this week
  await mediaHolder!.client.from('halaldor_times_drafts').update({ chosen_breaking_news_index: 1, chosen_rumor_id: null }).eq('week', 1);

  await supabase.functions.invoke('finalize-halaldor-times', { body: { week: 1 } });
  const { data: issue } = await supabase.from('halaldor_times_issues').select('*').eq('week', 1).single();
  await assert(!!issue, 'Newspaper finalizes and publishes after Media pick');
}
```

---

## Step 12 — Index Calculation (Up/Down Factors)

```typescript
async function testIndexCalculation() {
  await supabase.functions.invoke('calculate-daily-index');

  for (const p of players) {
    const { data: snapshot } = await supabase.from('index_snapshots')
      .select('*').eq('player_id', p.id).order('day', { ascending: false }).limit(1).single();
    await assert(!!snapshot.rank, `Player ${p.id} has a public rank after Index calculation`);
    await assert(snapshot.up_factors !== null && snapshot.down_factors !== null, `Player ${p.id} has both up_factors and down_factors populated`);
  }

  // Confirm raw_score is never exposed via the player's own authenticated client (RLS check)
  const { data: playerView } = await players[0].client.from('index_snapshots').select('raw_score').eq('player_id', players[0].id).single();
  await assert(playerView === null || playerView.raw_score === undefined, 'raw_score is never exposed to the player, even their own — RLS working correctly');
}
```

---

## Step 13 — Idempotency Check

```typescript
async function testIdempotency() {
  const { data: before } = await supabase.from('players').select('coins').eq('id', players[0].id).single();

  await supabase.functions.invoke('calculate-daily-index');
  await supabase.functions.invoke('calculate-daily-index'); // run it twice in a row deliberately

  const { data: after } = await supabase.from('players').select('coins').eq('id', players[0].id).single();
  await assert(before!.coins === after!.coins, 'Running the daily Index job twice does not double-apply any Coins effect');

  const { count: snapshotCount } = await supabase.from('index_snapshots')
    .select('*', { count: 'exact', head: true }).eq('player_id', players[0].id).eq('day', new Date().toISOString().slice(0, 10));
  await assert(snapshotCount === 1, 'Running the daily job twice does not create a duplicate index_snapshots row for the same day (unique constraint + idempotent upsert working)');
}
```

---

## Step 14 — Finale

```typescript
async function testFinale() {
  await supabase.from('season_config').update({ current_week: 9 }).eq('id', 1);
  await supabase.functions.invoke('check-finale-trigger');

  const { data: season } = await supabase.from('season_config').select('is_finale').single();
  await assert(season!.is_finale === true, 'Finale triggers correctly at week 9');

  const { data: finaleIssue } = await supabase.from('halaldor_times_issues').select('*').order('week', { ascending: false }).limit(1).single();
  await assert(!!finaleIssue, 'Finale newspaper edition generates');
}
```

---

## Runner

```typescript
async function main() {
  await setup();
  await verifyOnboarding();
  await testAPEconomy();
  await testRaceCondition();
  await testFrictionFee();
  await testSealedLobbying();
  await testCouncilElection();
  await testCouncilLaws();
  await testRumorDelay();
  await testInvestigations();
  await testContracts();
  await testNewspaper();
  await testIndexCalculation();
  await testIdempotency();
  await testFinale();

  console.log(process.exitCode === 1 ? '\n❌ SOME CHECKS FAILED — see above' : '\n✅ ALL CHECKS PASSED');
}

main();
```

---

## Running It

```bash
# 1. Confirm season_config.season_number = 0 before running (script refuses to run otherwise)
# 2. Set env vars: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, SUPABASE_ANON_KEY, TEST_PLAYER_PASSWORD
# 3. Run:
npx tsx scripts/simulate-week.ts

# 4. Read the output — every line is ✅ PASS or ❌ FAIL with a plain-English description
# 5. Fix any failures, re-run just that section if possible, then re-run the full script once clean
# 6. Once fully green, run the reset-to-season-1.sql script (see prior message) before starting the real season
```

---

## What This Does NOT Cover (still needs real humans)

- Whether 8 AP/day *feels* right — pacing is a judgment call, not a pass/fail
- Whether the Inbox/negotiation flow is actually pleasant to use
- Whether the newspaper is genuinely funny, not just structurally correct
- Real disagreement between two Council members co-signing a Law — a bot always cooperates on schedule; real friends might not

Run this script first to catch every mechanical bug for free. Then do one short real session (3-4 friends, 20-30 minutes) purely for the feel check — by then you're testing taste, not correctness.


ammar@gmail.com

ayaan@gmail.com

faris@gmail.com

hasan@gmail.com

ibrahim@gmail.com

jassim@gmail.com

suhaib@gmail.com

zuhaib@gmail.com

these are user emails of 8 players with password as Hasan,Ayaan similarly for each now do full simulation of all 8 weeks with season 0 for test purposes.