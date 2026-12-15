import QRCode from 'qrcode'
import { currentShop } from '@/lib/shop'
// RLS guarantees only this shop's staff can read the token.
export async function GET(req: Request, { params }: { params: Promise<{ id: string }> }) {
  const { id } = await params
  const { s } = await currentShop()
  const { data: c } = await s.from('customers').select('qr_token, client_code').eq('id', id).maybeSingle()
  if (!c) return new Response('Not found', { status: 404 })
  const svg = new URL(req.url).searchParams.get('format') === 'svg'
  const body = svg ? await QRCode.toString(c.qr_token, { type: 'svg', margin: 2 }) : new Uint8Array(await QRCode.toBuffer(c.qr_token, { margin: 2, width: 600 }))
  return new Response(body, { headers: {
    'Content-Type': svg ? 'image/svg+xml' : 'image/png',
    'Content-Disposition': `attachment; filename="${c.client_code}.${svg ? 'svg' : 'png'}"`, 'Cache-Control': 'private, no-store' } })
}
