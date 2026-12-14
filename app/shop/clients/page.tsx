import Link from 'next/link'
import { currentShop } from '@/lib/shop'
import AddClient from './add-client'
export default async function Clients({ searchParams }: { searchParams: Promise<{ q?: string }> }) {
  const { q = '' } = await searchParams
  const { s, shopId } = await currentShop()
  const { data: rows } = await s.rpc('search_customers', { p_shop: shopId, p_q: q })
  return (
    <main>
      <h1 className="mb-4 text-xl font-bold">Clients</h1>
      <AddClient />
      <form className="mb-4"><input className="inp" name="q" defaultValue={q} placeholder="Rechercher : prénom, nom, téléphone ou code" /></form>
      <ul className="space-y-2">
        {(rows ?? []).map((c: any) => (
          <li key={c.id}><Link href={`/shop/clients/${c.id}`} className="card flex justify-between">
            <span>{c.first_name} {c.last_name}<br /><small className="text-zinc-400">{c.client_code} · {c.phone ?? 'sans téléphone'}</small></span>
            <span className="text-amber-400">{c.visit_count} visites</span>
          </Link></li>
        ))}
        {!rows?.length && <p className="text-zinc-400">Aucun client.</p>}
      </ul>
    </main>
  )
}
