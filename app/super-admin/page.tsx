import { requireAdmin } from '@/lib/admin'
import { createShop, setShopStatus, logout } from './actions'
const MSG: Record<string, string> = {
  owner_not_found: 'Aucun compte avec cet email : créez-le d’abord dans Supabase (Authentication → Users).',
  forbidden: 'Accès refusé.',
}
export default async function SuperAdmin({ searchParams }: { searchParams: Promise<{ e?: string; ok?: string }> }) {
  const { e, ok } = await searchParams
  const s = await requireAdmin()
  const { data } = await s.rpc('admin_list_shops')
  const shops = (data ?? []) as any[]
  const sum = (k: string) => shops.reduce((a, x) => a + Number(x[k]), 0)
  const stats = [['Salons', shops.length], ['Actifs', shops.filter((x) => x.status === 'active').length],
    ['Suspendus', shops.filter((x) => x.status === 'suspended').length], ['Clients', sum('clients')], ['Visites', sum('visits')]]
  return (
    <div className="mx-auto max-w-4xl space-y-4 p-4">
      <header className="flex items-center"><b className="text-amber-400">BarberRewards · Super Admin</b>
        <form action={logout} className="ml-auto"><button className="text-zinc-400">Déconnexion</button></form></header>
      {ok && <p className="text-green-400">{ok}</p>}
      {e && <p className="text-red-400">{MSG[e] ?? (e.includes('shops_slug') ? 'Ce slug existe déjà.' : e.includes('check') ? 'Slug invalide (3-50 caractères : a-z, 0-9, -).' : e)}</p>}
      <div className="grid grid-cols-2 gap-2 sm:grid-cols-5">
        {stats.map(([k, v]) => <div key={k} className="card"><p className="text-zinc-400">{k}</p><p className="text-2xl font-bold text-amber-400">{v}</p></div>)}
      </div>
      <form action={createShop} className="card grid gap-2 sm:grid-cols-4">
        <input className="inp" name="name" placeholder="Nom du salon" required />
        <input className="inp" name="slug" placeholder="slug-du-salon" pattern="[a-z0-9\-]{3,50}" required />
        <input className="inp" name="email" type="email" placeholder="Email du owner" required />
        <button className="btn">Créer le salon</button>
      </form>
      <ul className="space-y-2">
        {shops.map((x) => (
          <li key={x.id} className="card flex flex-wrap items-center justify-between gap-2">
            <span><b>{x.name}</b> <small className="text-zinc-400">/{x.slug} · {x.owner_email ?? 'sans owner'}</small><br />
              <small className="text-zinc-400">{x.clients} clients · {x.visits} visites</small></span>
            <form action={setShopStatus}><input type="hidden" name="id" value={x.id} />
              <input type="hidden" name="status" value={x.status === 'active' ? 'suspended' : 'active'} />
              <button className="btn">{x.status === 'active' ? 'Suspendre' : 'Réactiver'}</button></form>
          </li>
        ))}
      </ul>
    </div>
  )
}
