import { redirect } from 'next/navigation'
import { sb } from '@/lib/supabase/server'
export async function currentShop() {
  const s = await sb()
  const { data: { user } } = await s.auth.getUser()
  if (!user) redirect('/login')
  const { data } = await s.from('shop_members').select('shop_id, role, shops(name)')
    .eq('user_id', user.id).eq('active', true).limit(1).maybeSingle()
  if (!data) redirect('/login?e=noshop')
  const shops = data.shops as unknown as { name: string }
  return { s, shopId: data.shop_id as string, name: shops.name, role: data.role as string }
}
