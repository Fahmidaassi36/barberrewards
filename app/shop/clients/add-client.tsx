'use client'
import { useActionState, useState } from 'react'
import Link from 'next/link'
import { addClient, type AddState } from '../actions'
export default function AddClient() {
  const [open, setOpen] = useState(false)
  const [st, action, pending] = useActionState<AddState, FormData>(addClient, { status: 'idle' })
  return (
    <div className="mb-4">
      <button className="btn" onClick={() => setOpen(!open)}>+ Ajouter un client</button>
      {open && (
        <form action={action} className="card mt-3 space-y-2">
          <input className="inp" name="first" placeholder="Prénom *" required />
          <input className="inp" name="last" placeholder="Nom *" required />
          <input className="inp" name="phone" placeholder="Téléphone (optionnel)" inputMode="tel" />
          {st.status === 'error' && <p className="text-red-400">Erreur : {st.msg}</p>}
          {st.status === 'created' && <p className="text-green-400">Client créé : {st.code} — <Link className="underline" href={`/shop/clients/${st.id}`}>ouvrir la fiche</Link></p>}
          {st.status === 'duplicates' && (
            <div className="rounded-xl border border-amber-400 p-3">
              <p className="mb-2 text-amber-400">Clients similaires déjà enregistrés :</p>
              {st.matches!.map((m) => (
                <Link key={m.id} href={`/shop/clients/${m.id}`} className="block py-1 underline">
                  {m.first_name} {m.last_name} — {m.phone ?? 'sans téléphone'} — {m.client_code}
                </Link>
              ))}
              <button name="force" value="1" disabled={pending} className="btn mt-2">Ce n’est pas lui : créer quand même</button>
            </div>
          )}
          <button className="btn" disabled={pending}>Enregistrer</button>
        </form>
      )}
    </div>
  )
}
