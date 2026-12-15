'use server'
import { redirect } from 'next/navigation'
import { revalidatePath } from 'next/cache'
import { requireAdmin } from '@/lib/admin'
import { sb } from '@/lib/supabase/server'

export async function createShop(f: FormData) {
  const s = await requireAdmin()
  const { error } = await s.rpc('create_shop', {
    p_name: String(f.get('name') ?? '').trim(), p_slug: String(f.get('slug') ?? '').trim().toLowerCase(),
    p_owner_email: String(f.get('email') ?? '').trim(),
  })
  revalidatePath('/super-admin')
  redirect('/super-admin?' + (error ? 'e=' + encodeURIComponent(error.message) : 'ok=Salon créé'))
}

export async function setShopStatus(f: FormData) {
  const s = await requireAdmin()
  const { error } = await s.rpc('admin_set_shop_status', { p_shop: String(f.get('id')), p_status: String(f.get('status')) })
  revalidatePath('/super-admin')
  redirect('/super-admin' + (error ? '?e=' + encodeURIComponent(error.message) : ''))
}

export async function logout() {
  const s = await sb()
  await s.auth.signOut()
  redirect('/login')
}
