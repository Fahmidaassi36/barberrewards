import Link from 'next/link'
import { currentShop } from '@/lib/shop'
import { logout } from './actions'
export default async function ShopLayout({ children }: { children: React.ReactNode }) {
  const { name } = await currentShop()
  return (
    <div className="mx-auto max-w-3xl p-4">
      <header className="mb-6 flex flex-wrap items-center gap-4">
        <b className="text-amber-400">{name}</b>
        <Link href="/shop/clients">Clients</Link>
        <Link href="/shop/scan">Scanner</Link>
        <form action={logout} className="ml-auto"><button className="text-zinc-400">Déconnexion</button></form>
      </header>
      {children}
    </div>
  )
}
