import { notFound } from 'next/navigation'
import QRCode from 'qrcode'
import { currentShop } from '@/lib/shop'
import { confirmVisit, updateClient } from '../../actions'
export default async function Client({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<{ e?: string; ok?: string }> }) {
  const { id } = await params
  const { e, ok } = await searchParams
  const { s } = await currentShop()
  const { data: c } = await s.from('customers').select('*').eq('id', id).maybeSingle()
  if (!c) notFound()
  const [{ data: sc }, { data: visits }, { data: rewards }] = await Promise.all([
    s.from('shop_customers').select('visit_count, points').eq('customer_id', id).single(),
    s.from('visits').select('id, created_at, method').eq('customer_id', id).order('created_at', { ascending: false }).limit(20),
    s.from('rewards').select('id, label, status, code').eq('customer_id', id).order('created_at', { ascending: false }),
  ])
  const qr = await QRCode.toDataURL(c.qr_token, { margin: 2, width: 240 })
  const key = crypto.randomUUID()
  return (
    <main className="space-y-4">
      <h1 className="text-xl font-bold">{c.first_name} {c.last_name} <span className="text-amber-400">{c.client_code}</span></h1>
      {ok && <p className="text-green-400">{ok}</p>}
      {e && <p className="text-red-400">{e === 'too_soon' ? 'Visite déjà enregistrée récemment.' : e}</p>}
      <div className="card flex flex-wrap items-center gap-4">
        <img src={qr} alt="QR client" width={160} height={160} className="rounded-lg" />
        <div className="space-y-2">
          <p>Visites : <b className="text-amber-400">{sc?.visit_count ?? 0}</b> · Points : <b className="text-amber-400">{sc?.points ?? 0}</b></p>
          <form action={confirmVisit}><input type="hidden" name="id" value={id} /><input type="hidden" name="key" value={key} />
            <button className="btn">Confirmer la visite</button></form>
        </div>
      </div>
      <form action={updateClient} className="card space-y-2">
        <input type="hidden" name="id" value={id} />
        <input className="inp" name="first" defaultValue={c.first_name} required />
        <input className="inp" name="last" defaultValue={c.last_name} required />
        <input className="inp" name="phone" defaultValue={c.phone ?? ''} placeholder="Téléphone (optionnel)" />
        <button className="btn">Modifier</button>
      </form>
      <section className="card"><h2 className="mb-2 font-semibold">Récompenses</h2>
        {rewards?.length ? rewards.map((r) => <p key={r.id}>{r.label} — {r.status} — {r.code}</p>) : <p className="text-zinc-400">Aucune.</p>}</section>
      <section className="card"><h2 className="mb-2 font-semibold">Historique des visites</h2>
        {visits?.length ? visits.map((v) => <p key={v.id}>{new Date(v.created_at).toLocaleString('fr-FR')}</p>) : <p className="text-zinc-400">Aucune visite.</p>}</section>
    </main>
  )
}
