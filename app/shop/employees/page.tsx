import { redirect } from 'next/navigation'
import { currentShop } from '@/lib/shop'
import { addEmployee, toggleEmployee } from '../actions'
export default async function Employees({ searchParams }: { searchParams: Promise<{ e?: string; ok?: string }> }) {
  const { e, ok } = await searchParams
  const { s, shopId, role } = await currentShop()
  if (role !== 'owner') redirect('/shop/clients')
  const { data: staff } = await s.rpc('list_staff', { p_shop: shopId })
  return (
    <main className="space-y-4">
      <h1 className="text-xl font-bold">Employés</h1>
      {ok && <p className="text-green-400">Employé ajouté.</p>}
      {e && <p className="text-red-400">{e === 'user_not_found' ? 'Aucun compte avec cet email. Créez d’abord le compte dans Supabase (Authentication → Users).' : e}</p>}
      <form action={addEmployee} className="card flex gap-2">
        <input className="inp" name="email" type="email" placeholder="Email du compte de l’employé" required />
        <button className="btn">Ajouter</button>
      </form>
      <ul className="space-y-2">
        {(staff ?? []).map((m: any) => (
          <li key={m.user_id} className="card flex items-center justify-between">
            <span>{m.email} <small className="text-zinc-400">({m.role}{m.active ? '' : ', désactivé'})</small></span>
            {m.role === 'employee' && (
              <form action={toggleEmployee}><input type="hidden" name="user" value={m.user_id} />
                <input type="hidden" name="active" value={m.active ? '0' : '1'} />
                <button className="btn">{m.active ? 'Désactiver' : 'Réactiver'}</button></form>
            )}
          </li>
        ))}
      </ul>
    </main>
  )
}
