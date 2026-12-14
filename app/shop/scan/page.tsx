import { scan } from '../actions'
export default async function Scan({ searchParams }: { searchParams: Promise<{ e?: string }> }) {
  const { e } = await searchParams
  return (
    <main className="space-y-3">
      <h1 className="text-xl font-bold">Scanner un client</h1>
      {e && <p className="text-red-400">QR inconnu ou client d’un autre salon.</p>}
      <form action={scan} className="space-y-2">
        <input className="inp" name="token" autoFocus placeholder="Scannez le QR (lecteur) ou collez le code" required />
        <button className="btn">Ouvrir la fiche</button>
      </form>
    </main>
  )
}
