import { redirect } from 'next/navigation'
import { sb } from '@/lib/supabase/server'
export async function isSuperAdmin(s: Awaited<ReturnType<typeof sb>>, uid: string) {
  const { data } = await s.from('profiles').select('is_super_admin').eq('id', uid).maybeSingle()
  return !!data?.is_super_admin
}
// UX guard; the database functions re-check is_super_admin on every call.
export async function requireAdmin() {
  const s = await sb()
  const { data: { user } } = await s.auth.getUser()
  if (!user) redirect('/login')
  if (!(await isSuperAdmin(s, user.id))) redirect('/shop/clients')
  return s
}
