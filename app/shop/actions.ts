'use server'
import { redirect } from 'next/navigation'
import { revalidatePath } from 'next/cache'
import { currentShop } from '@/lib/shop'
import { sb } from '@/lib/supabase/server'

export type AddState = { status: 'idle' | 'created' | 'duplicates' | 'error'; matches?: any[]; id?: string; code?: string; msg?: string }

export async function addClient(_: AddState, f: FormData): Promise<AddState> {
  const { s, shopId } = await currentShop()
  const { data, error } = await s.rpc('create_customer', {
    p_shop: shopId, p_first: String(f.get('first') ?? ''), p_last: String(f.get('last') ?? ''),
    p_phone: String(f.get('phone') ?? '') || null, p_force: f.get('force') === '1',
  })
  if (error) return { status: 'error', msg: error.message }
  if (data.status === 'duplicates') return { status: 'duplicates', matches: data.matches }
  revalidatePath('/shop/clients')
  return { status: 'created', id: data.customer.id, code: data.customer.client_code }
}

export async function updateClient(f: FormData) {
  const { s } = await currentShop()
  const id = String(f.get('id'))
  const { error } = await s.from('customers').update({
    first_name: String(f.get('first')).trim(), last_name: String(f.get('last')).trim(),
    phone: String(f.get('phone') ?? '').trim() || null,
  }).eq('id', id)
  redirect(`/shop/clients/${id}?${error ? 'e=' + encodeURIComponent(error.message) : 'ok=Client mis à jour'}`)
}

export async function confirmVisit(f: FormData) {
  const { s, shopId } = await currentShop()
  const id = String(f.get('id'))
  const { error } = await s.rpc('confirm_visit', { p_shop: shopId, p_customer: id, p_key: String(f.get('key')), p_method: 'qr' })
  revalidatePath(`/shop/clients/${id}`)
  redirect(`/shop/clients/${id}?${error ? 'e=' + encodeURIComponent(error.message) : 'ok=Visite confirmée'}`)
}

export async function scan(f: FormData) {
  const s = await sb()
  const { data } = await s.rpc('find_customer_by_qr', { p_token: String(f.get('token') ?? '').trim() })
  if (!data?.length) redirect('/shop/scan?e=1')
  redirect(`/shop/clients/${data[0].id}`)
}

export async function logout() {
  const s = await sb()
  await s.auth.signOut()
  redirect('/login')
}

export async function addEmployee(f: FormData) {
  const { s, shopId } = await currentShop()
  const { error } = await s.rpc('add_employee', { p_shop: shopId, p_email: String(f.get('email') ?? '') })
  revalidatePath('/shop/employees')
  redirect('/shop/employees?' + (error ? 'e=' + encodeURIComponent(error.message) : 'ok=1'))
}

export async function toggleEmployee(f: FormData) {
  const { s, shopId } = await currentShop()
  await s.rpc('set_employee_active', { p_shop: shopId, p_user: String(f.get('user')), p_active: f.get('active') === '1' })
  revalidatePath('/shop/employees')
  redirect('/shop/employees')
}