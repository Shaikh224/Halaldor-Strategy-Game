import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
const headers = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type' }
Deno.serve(async request => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers })
  try {
    const token = request.headers.get('Authorization')?.replace('Bearer ', ''); if (!token) throw new Error('Authentication required')
    const url = Deno.env.get('SUPABASE_URL')!; const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!; const db = createClient(url, serviceKey); const { data: { user } } = await db.auth.getUser(token); const { data: admin } = await db.from('admin_users').select('user_id').eq('user_id', user?.id).maybeSingle(); if (!admin) throw new Error('Admin access required')
    const { action, key, value, enabled, job, announcement } = await request.json()
    if (action === 'set_config') {
      if (!key) throw new Error('Configuration key is required')
      const { data: row, error: readError } = await db.from('game_config').select('key').eq('key', key).maybeSingle(); if (readError) throw readError; if (!row) throw new Error('Unknown configuration key')
      const { error } = await db.from('game_config').update({ value, updated_at: new Date().toISOString() }).eq('key', key); if (error) throw error
      const { data: season } = await db.from('season_config').select('current_week').eq('id', 1).maybeSingle()
      await db.from('game_events').insert({ event_type: 'admin_rule_changed', metadata: { title: 'Game rule updated', detail: String(key) }, week: season?.current_week ?? 0, visible_publicly: false })
    } else if (action === 'set_action_cost') {
      if (!key || !Number.isFinite(Number(value)) || Number(value) < 0) throw new Error('A non-negative Action Point cost is required')
      const { data: row, error: readError } = await db.from('action_costs').select('action_key').eq('action_key', key).maybeSingle(); if (readError) throw readError; if (!row) throw new Error('Unknown action key')
      const { error } = await db.from('action_costs').update({ ap_cost: Math.floor(Number(value)) }).eq('action_key', key); if (error) throw error
      const { data: season } = await db.from('season_config').select('current_week').eq('id', 1).maybeSingle()
      await db.from('game_events').insert({ event_type: 'admin_action_cost_changed', metadata: { title: 'Action cost updated', detail: String(key) + ': ' + Math.floor(Number(value)) + ' AP' }, week: season?.current_week ?? 0, visible_publicly: false })    } else if (action === 'set_flag') {
      if (!key) throw new Error('Feature flag key is required')
      const { data: row, error: readError } = await db.from('feature_flags').select('key').eq('key', key).maybeSingle(); if (readError) throw readError; if (!row) throw new Error('Unknown feature flag')
      const { error } = await db.from('feature_flags').update({ enabled: Boolean(enabled) }).eq('key', key); if (error) throw error
      const { data: season } = await db.from('season_config').select('current_week').eq('id', 1).maybeSingle()
      await db.from('game_events').insert({ event_type: 'admin_feature_changed', metadata: { title: 'Feature flag updated', detail: String(key) + ': ' + (enabled ? 'enabled' : 'disabled') }, week: season?.current_week ?? 0, visible_publicly: false })
    } else if (action === 'pause') await db.from('season_config').update({ is_paused: Boolean(value) }).eq('id', 1)
    else if (action === 'announcement') { if (!announcement?.title) throw new Error('Announcement title is required'); const { data: season } = await db.from('season_config').select('current_week').eq('id', 1).single(); const { error } = await db.from('game_events').insert({ event_type: 'admin_announcement', metadata: { title: announcement.title, detail: announcement.detail ?? '' }, week: season?.current_week ?? 0, visible_publicly: true }); if (error) throw error }
    else if (action === 'analytics') {
      const [snapshots, rumors, syndicates, members, pairs] = await Promise.all([
        db.from('index_snapshots').select('player_id,day,week,rank,raw_score').order('day', { ascending: false }).limit(64),
        db.from('rumors').select('id,publisher_id,target_id,content,claimed_evidence_level,system_classification,resolved,is_anonymous').order('published_at', { ascending: false }).limit(50),
        db.from('syndicates').select('id,name,is_exposed,formed_at'),
        db.from('syndicate_members').select('syndicate_id,player_id'),
        db.from('association_pairs').select('player_a_id,player_b_id,cooperation_count,diminishing_multiplier').order('cooperation_count', { ascending: false }).limit(20)
      ])
      return new Response(JSON.stringify({ ok: true, raw_scores: snapshots.data ?? [], rumors: rumors.data ?? [], syndicates: syndicates.data ?? [], syndicate_members: members.data ?? [], association_pairs: pairs.data ?? [] }), { headers: { ...headers, 'Content-Type': 'application/json' } })
    }
    else if (action === 'force_job') { const allowed = ['process-daily','process-weekly','resolve-rumors','resolve-investigations','process-complaints','resolve-predictions','resolve-votes','calculate-index','generate-halaldor-times','finalize-halaldor-times']; if (!allowed.includes(job)) throw new Error('Unsupported job'); const response = await fetch(`${url}/functions/v1/${job}`, { method: 'POST', headers: { Authorization: `Bearer ${serviceKey}`, 'Content-Type': 'application/json' } }); if (!response.ok) throw new Error(`Job ${job} failed: ${await response.text()}`) }
    else throw new Error('Unsupported admin action')
    return new Response(JSON.stringify({ ok: true, message: action === 'set_config' ? 'Rule saved to the live server.' : action === 'set_flag' ? 'Feature flag saved to the live server.' : action === 'set_action_cost' ? 'Action cost saved to the live server.' : 'Action completed.' }), { headers: { ...headers, 'Content-Type': 'application/json' } })
  } catch (error) { return new Response(JSON.stringify({ error: String(error) }), { status: 400, headers: { ...headers, 'Content-Type': 'application/json' } }) }
})
