import { redirect } from 'next/navigation'
import { isSuperAdmin } from '@/lib/admin'
import { sb } from '@/lib/supabase/server'
async function login(f: FormData) {
  'use server'
  const s = await sb()
  const { data, error } = await s.auth.signInWithPassword({ email: String(f.get('email')), password: String(f.get('password')) })
  if (error) redirect('/login?e=1&m=' + encodeURIComponent(error.message))
  redirect((await isSuperAdmin(s, data.user.id)) ? '/super-admin' : '/shop/clients')
}
export default async function Login({ searchParams }: { searchParams: Promise<{ e?: string; m?: string }> }) {
  const { e, m } = await searchParams
  return (
    <main className="mx-auto mt-24 max-w-sm space-y-4 p-4">
      <h1 className="text-2xl font-bold text-amber-400">BarberRewards</h1>
      {e === '1' && <p className="text-red-400">Connexion refusée : {m}</p>}
      {e === 'suspended' && <p className="text-red-400">Ce salon est suspendu. Contactez l’administrateur.</p>}
      {e === 'noshop' && <p className="text-red-400">Aucun salon associé à ce compte.</p>}
      <form action={login} className="space-y-3">
        <input className="inp" name="email" type="email" placeholder="Email" required />
        <input className="inp" name="password" type="password" placeholder="Mot de passe" required />
        <button className="btn w-full">Se connecter</button>
      </form>
    </main>
  )
}