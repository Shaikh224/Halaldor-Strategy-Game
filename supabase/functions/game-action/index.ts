import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
const headers = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS', 'Access-Control-Max-Age': '86400' }
Deno.serve(async request => {
  let actorId: string | null = null
  let consumed = { cost: 0, remaining: null } as { cost: number; remaining: number | null }
  let requestedAction = ''
  let db: any = null
  let tradeSettlement: any = null
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers })
  try {
    const token = request.headers.get('Authorization')?.replace('Bearer ', '')
    if (!token) throw new Error('Authentication required')
    db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!)
    const { data: { user } } = await db.auth.getUser(token); if (!user) throw new Error('Authentication required')
    const { data: actor } = await db.from('players').select('id,ticker,npc_mode,is_bankrupt').eq('auth_user_id', user.id).single(); if (!actor) throw new Error('Complete onboarding first'); actorId = actor.id
    const { data: season } = await db.from('season_config').select('current_week').eq('id', 1).single(); const currentWeek = season?.current_week ?? 0
    const { action, ...payload } = await request.json(); requestedAction = action; if (actor.npc_mode) throw new Error('NPC players do not take actions')
    const freeActions = ['council_ballot', 'community_vote', 'vonc_cosign', 'choose_headline', 'choose_world_event', 'reject_contract', 'respond_syndicate_invite', 'approve_institution', 'signoff_institution', 'propose_law', 'cosign_law', 'accept_contract', 'second_complaint', 'institution_action', 'call_community_vote', 'weekly_meeting', 'purchase_lifestyle_asset', 'liquidate_lifestyle_asset', 'fulfill_contract', 'award_bounty']
    { const gate = await db.rpc('assert_actions_open'); if (gate.error) throw gate.error }
    if (!freeActions.includes(action)) { const reservation = await db.rpc('consume_action_points', { p_player: actor.id, p_action: action }); if (reservation.error) throw reservation.error; if (!reservation.data) throw new Error('Unable to reserve Action Points'); consumed = reservation.data }
    if (action === 'trade') {
      if ((await db.rpc('law_modifier', { p_target: actor.id, p_action: 'trade' })).data) throw new Error('A temporary law blocks trading')
      if (!payload.stock_player_id || !['buy', 'sell'].includes(payload.side)) throw new Error('Trade side and stock are required')
      const { data: settlement, error: settlementError } = await db.rpc('execute_trade', { p_trader: actor.id, p_stock_player: payload.stock_player_id, p_side: payload.side, p_shares: Number(payload.shares ?? 1) }); if (settlementError) throw settlementError
      tradeSettlement = settlement
      const buyer = payload.side === 'buy' ? actor.id : settlement.counterparty; const seller = payload.side === 'buy' ? settlement.counterparty : actor.id; const { error: tradeError } = await db.from('trades').insert({ buyer_id: buyer, seller_id: seller, stock_player_id: payload.stock_player_id, shares: Number(payload.shares ?? 1), price_per_share: settlement.price, total_coins: settlement.total, fee_pct_applied: settlement.friction_pct, trade_type: 'market_' + payload.side, week: currentWeek }); if (tradeError) throw tradeError
      await db.from('game_events').insert({ event_type: 'trade', actor_id: actor.id, target_id: payload.stock_player_id, metadata: { title: `${actor.ticker} completed a ${payload.side} trade`, detail: `${payload.shares ?? 1} share(s) settled at ${settlement.price}`, side: payload.side, settlement }, week: currentWeek, visible_publicly: true })
    } else if (action === 'purchase_lifestyle_asset') {
      const { error } = await db.rpc('purchase_lifestyle_asset', { p_player: actor.id, p_asset_key: payload.asset_key }); if (error) throw error
    } else if (action === 'liquidate_lifestyle_asset') {
      const { error } = await db.rpc('liquidate_lifestyle_asset', { p_player: actor.id, p_asset_id: payload.asset_id }); if (error) throw error
    } else if (action === 'choose_world_event') {
      const { error } = await db.rpc('choose_world_event', { p_player: actor.id, p_week: currentWeek, p_event_key: payload.event_key }); if (error) throw error
    } else if (action === 'institution_action') {
      const { error } = await db.rpc('create_institution_action', { p_actor: actor.id, p_week: currentWeek, p_institution: payload.institution, p_action_type: payload.action_type, p_target: payload.target_id ?? null, p_metadata: payload.metadata ?? {}, p_requires_two_of_three: payload.requires_two_of_three !== false, p_requires_council_signoff: Boolean(payload.requires_council_signoff) }); if (error) throw error
    } else if (action === 'lobby') {
      if ((await db.rpc('law_modifier', { p_target: actor.id, p_action: 'lobby' })).data) throw new Error('A temporary law blocks lobbying')
      if (!['media', 'finance', 'intelligence'].includes(payload.institution as string)) throw new Error('Institution is required')
      const { error: lobbyError } = await db.rpc('place_lobby_bid', { p_bidder: actor.id, p_institution: payload.institution, p_week: currentWeek, p_bid: Number(payload.influence_bid ?? 0) }); if (lobbyError) throw lobbyError
      await db.from('game_events').insert({ event_type: 'lobby_placed', actor_id: actor.id, metadata: { title: `${actor.ticker} placed a sealed ${payload.institution} bid`, detail: 'Bid remains hidden until the weekly close' }, week: currentWeek, visible_publicly: false })
    } else if (action === 'publish_rumor') {
      const { error } = await db.rpc('publish_rumor', { p_publisher: actor.id, p_target: payload.target_id ?? null, p_content: String(payload.content ?? ''), p_evidence_level: payload.evidence_level ?? 'low', p_anonymous: Boolean(payload.anonymous), p_source: payload.source ?? null }); if (error) throw error
    } else if (action === 'verify_rumor') {
      const { error } = await db.rpc('verify_rumor', { p_player: actor.id, p_rumor: payload.rumor_id }); if (error) throw error
    } else if (action === 'call_community_vote') {
      const { error } = await db.rpc('call_community_vote', { p_actor: actor.id, p_week: currentWeek, p_title: String(payload.title ?? ''), p_description: payload.description ?? null }); if (error) throw error
    } else if (action === 'weekly_meeting') {
      const { error } = await db.rpc('post_weekly_meeting', { p_actor: actor.id, p_week: currentWeek, p_message: String(payload.message ?? '') }); if (error) throw error
    } else if (action === 'negotiate') {
      const { error } = await db.rpc('propose_contract', { p_offerer: actor.id, p_recipient: payload.recipient_id, p_contract_json: payload.contract_json ?? {}, p_message: payload.message ?? null, p_deadline: payload.deadline ?? new Date(Date.now() + 48 * 60 * 60 * 1000).toISOString() }); if (error) throw error
    } else if (action === 'investigate') {
      const { error } = await db.rpc('start_investigation', { p_investigator: actor.id, p_target: payload.target_id, p_type: payload.investigation_type ?? 'general', p_evidence: Number(payload.evidence_spent ?? 1) }); if (error) throw error
    } else if (action === 'complaint') {
      const { error } = await db.from('complaints').insert({ filer_id: actor.id, target_action_event_id: payload.event_id, reason: String(payload.reason ?? 'Review requested') }); if (error) throw error
    } else if (action === 'predict') {
      const { data: prediction } = await db.from('predictions').select('resolves_at,resolved').eq('id', payload.prediction_id).single(); const { data: lockCfg } = await db.from('game_config').select('value').eq('key', 'prediction_lock_hours').maybeSingle(); const lockMs = Number(lockCfg?.value ?? 0) * 3600000; if (!prediction || prediction.resolved || new Date(prediction.resolves_at).getTime() - lockMs <= Date.now()) throw new Error('Prediction is closed'); const { error } = await db.from('prediction_bets').insert({ prediction_id: payload.prediction_id, bettor_id: actor.id, answer: String(payload.answer ?? '') }); if (error) throw error
    } else if (action === 'council_ballot') { const { data: voteDayCfg } = await db.from('game_config').select('value').eq('key', 'council_vote_day').maybeSingle(); const voteDay = String(voteDayCfg?.value ?? 'Sun').replaceAll('"', ''); const weekday = new Intl.DateTimeFormat('en-US', { timeZone: 'Asia/Kolkata', weekday: 'short' }).format(new Date()); if (voteDay !== 'any' && weekday !== voteDay) throw new Error('Council voting opens each ' + voteDay + 'day'); const { data: existingBallot } = await db.from('council_ballots').select('id').eq('week', currentWeek).eq('voter_id', actor.id).maybeSingle(); if (existingBallot) throw new Error('Your Council ballot is already recorded for this week');
      const { error } = await db.from('council_ballots').insert({ week: currentWeek, voter_id: actor.id, candidate_id: payload.candidate_id ?? actor.id, cast_at: new Date().toISOString() }); if (error) throw error
    } else if (action === 'community_vote') {
      const { error } = await db.rpc('cast_community_vote', { p_vote_id: payload.vote_id, p_voter: actor.id, p_choice: payload.choice }); if (error) throw error
    } else if (action === 'use_artifact') {
      const { error } = await db.rpc('use_artifact', { p_player: actor.id, p_artifact: payload.artifact_id, p_used_on: payload.used_on ?? null }); if (error) throw error
    } else if (action === 'choose_headline') {
      const { error } = await db.rpc('choose_times_headline', { p_player: actor.id, p_week: currentWeek, p_index: Number(payload.choice_index), p_rumor_id: payload.rumor_id ?? null }); if (error) throw error
    } else if (action === 'vonc_cosign') {
      const { error } = await db.rpc('open_vonc_vote', { p_week: currentWeek, p_institution: payload.institution, p_cosigner: actor.id, p_fast_track: Boolean(payload.fast_track) }); if (error) throw error
    } else if (action === 'propose_law') {
      const { data: lawId, error } = await db.rpc('propose_council_law', { p_actor: actor.id, p_week: currentWeek, p_law: payload.law_key, p_target: payload.target_id ?? null }); if (error) throw error
      await db.from('game_events').insert({ event_type: 'council_law_proposed', actor_id: actor.id, metadata: { title: 'Council Law proposed', law_id: lawId }, week: Number(payload.week ?? 1), visible_publicly: false })
    } else if (action === 'cosign_law') {
      const { error } = await db.rpc('cosign_council_law', { p_law_id: payload.law_id, p_actor: actor.id }); if (error) throw error
    } else if (action === 'approve_institution') {
      const { error } = await db.rpc('approve_institution_action', { p_action: payload.institution_action_id, p_player: actor.id, p_approved: Boolean(payload.approved) }); if (error) throw error
    } else if (action === 'signoff_institution') {
      const { error } = await db.rpc('signoff_institution_action', { p_action: payload.institution_action_id, p_player: actor.id, p_approved: Boolean(payload.approved) }); if (error) throw error
    } else if (action === 'second_complaint') {
      const { error } = await db.rpc('second_complaint', { p_complaint: payload.complaint_id, p_player: actor.id }); if (error) throw error
    } else if (action === 'create_syndicate') {
      const { error } = await db.rpc('create_syndicate', { p_player: actor.id, p_name: payload.name }); if (error) throw error
    } else if (action === 'invite_syndicate') {
      const { error } = await db.rpc('invite_to_syndicate', { p_syndicate: payload.syndicate_id, p_inviter: actor.id, p_invitee: payload.invitee_id }); if (error) throw error
    } else if (action === 'respond_syndicate_invite') {
      const { error } = await db.rpc('respond_syndicate_invite', { p_invite: payload.invite_id, p_player: actor.id, p_accept: Boolean(payload.accept) }); if (error) throw error
    } else if (action === 'reject_contract') {
      const { error } = await db.rpc('respond_contract', { p_contract: payload.contract_id, p_player: actor.id, p_response: 'reject' }); if (error) throw error
    } else if (action === 'counter_contract') {
      const { error } = await db.rpc('counter_contract', { p_contract: payload.contract_id, p_player: actor.id, p_contract_json: payload.contract_json ?? {}, p_message: payload.message ?? null, p_deadline: payload.deadline ?? new Date(Date.now() + 48 * 60 * 60 * 1000).toISOString() }); if (error) throw error
    } else if (action === 'accept_contract') {
      const { error } = await db.rpc('accept_contract', { p_contract: payload.contract_id, p_player: actor.id }); if (error) throw error
    } else if (action === 'fulfill_contract') {
      const { error } = await db.rpc('fulfill_contract', { p_contract: payload.contract_id, p_player: actor.id }); if (error) throw error
    } else if (action === 'post_bounty') {
      const { error } = await db.rpc('post_bounty', { p_player: actor.id, p_title: String(payload.title ?? ''), p_amount: Number(payload.amount ?? 0), p_target: payload.target_id ?? null }); if (error) throw error
    } else if (action === 'award_bounty') {
      const { error } = await db.rpc('award_bounty', { p_bounty: payload.bounty_id, p_poster: actor.id, p_claimant: payload.claimant_id }); if (error) throw error
    } else {
      await db.from('game_events').insert({ event_type: action, actor_id: actor.id, metadata: { title: `${actor.ticker} started ${action.replaceAll('_', ' ')}`, detail: 'Action accepted by the server' }, week: currentWeek, visible_publicly: true })
    }
    return new Response(JSON.stringify({ ok: true, action, ap: consumed, settlement: tradeSettlement }), { headers: { ...headers, 'Content-Type': 'application/json' } })
  } catch (error) { if (db && actorId && consumed.cost > 0) await db.rpc('refund_action_points', { p_player: actorId, p_action: requestedAction }); const details = error && typeof error === 'object' ? error as { message?: string; details?: string; hint?: string; code?: string } : null; const message = error instanceof Error ? error.message : details?.message ?? details?.details ?? details?.hint ?? (details?.code ? 'Database error ' + details.code : String(error)); return new Response(JSON.stringify({ error: message, code: details?.code, details: details?.details, hint: details?.hint }), { status: 400, headers: { ...headers, 'Content-Type': 'application/json' } }) }
})





