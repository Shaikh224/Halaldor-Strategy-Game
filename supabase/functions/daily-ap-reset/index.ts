import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
Deno.serve(async () => {
  const db=createClient(Deno.env.get('SUPABASE_URL')!,Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!)
  const {data}=await db.from('game_config').select('value').eq('key','ap_daily_allowance').single(); const ap=Number(data?.value??8)
  const {data: players}=await db.from('players').select('id')
  for (const player of players ?? []) { const {data: arrest}=await db.from('modifiers').select('value_json').eq('target_type','player').eq('target_id',player.id).gt('expires_at',new Date().toISOString()).eq('modifier_type','council_law').contains('value_json',{ap_multiplier:0.5}).maybeSingle(); const allowance=arrest ? Math.floor(ap*Number(arrest.value_json?.ap_multiplier??0.5)) : ap; await db.from('players').update({ap_remaining_today:allowance,ap_last_reset:new Date().toISOString()}).eq('id',player.id) }
  return new Response(JSON.stringify({ok:true,ap}),{status:200,headers:{'Content-Type':'application/json'}})
})