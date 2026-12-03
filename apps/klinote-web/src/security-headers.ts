// Security headers for every page and server-function response.
//
// Why these live in code and not only in netlify.toml: Netlify applies
// `[[headers]]` to static files but not to responses from the SSR function,
// and every HTML page on this site comes from the SSR function. Measured after
// the 2026-12-03 deploy: /og.png carried the CSP, / carried none — and neither
// did Referrer-Policy or Permissions-Policy, which had been in netlify.toml
// since the site launched and had never reached a page.
//
// netlify.toml keeps the same values for the static files it does cover.
// site.yml checks the two copies of the CSP are identical, so a host added
// here cannot silently be missing there, or the reverse.
//
// The CSP matches what the built page loads: TanStack Start hydrates with
// inline <script> blocks (no nonce here, hence 'unsafe-inline'), motion and
// React set inline styles, images are hot-linked from qclay.design, and the
// contact form posts to a same-origin server function. Resend and Netlify
// Blobs are called server-side and do not belong in connect-src.
export const contentSecurityPolicy =
  "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data: https://qclay.design; font-src 'self'; connect-src 'self'; frame-ancestors 'none'; form-action 'self'; base-uri 'self'; object-src 'none'"

export const securityHeaders: Record<string, string> = {
  'Content-Security-Policy': contentSecurityPolicy,
  'X-Frame-Options': 'DENY',
  'Referrer-Policy': 'strict-origin-when-cross-origin',
  'Permissions-Policy': 'camera=(), microphone=(), geolocation=(), payment=()',
  'X-Content-Type-Options': 'nosniff',
}

/** Add any header the response does not already set. Never overrides. */
export function withSecurityHeaders(response: Response): Response {
  const missing = Object.entries(securityHeaders).filter(
    ([name]) => !response.headers.has(name),
  )
  if (missing.length === 0) return response
  try {
    for (const [name, value] of missing) response.headers.set(name, value)
    return response
  } catch {
    // Some responses have immutable headers (e.g. a fetched Response passed
    // through). Copy rather than drop the response.
    const headers = new Headers(response.headers)
    for (const [name, value] of missing) headers.set(name, value)
    return new Response(response.body, {
      status: response.status,
      statusText: response.statusText,
      headers,
    })
  }
}
