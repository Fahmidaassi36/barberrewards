import './globals.css'
export const metadata = { title: 'BarberRewards' }
export default function Root({ children }: { children: React.ReactNode }) {
  return <html lang="fr"><body className="min-h-screen bg-black text-white antialiased">{children}</body></html>
}
