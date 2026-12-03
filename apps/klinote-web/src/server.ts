// Custom server entry: the default TanStack Start handler, with security
// headers added to every response. See security-headers.ts for why this
// cannot be left to netlify.toml.
//
// Deliberately a server entry and not request middleware in src/start.ts:
// when src/start.ts exists, its requestMiddleware *replaces* TanStack's
// default CSRF middleware for server functions
// (@tanstack/start-server-core createStartHandler, `startInstance ?
// startOptions.requestMiddleware : [defaultCsrfMiddleware]`). Adding headers
// that way would have quietly removed CSRF protection from the contact form.
import { createServerEntry } from '@tanstack/react-start/server-entry'
import { createStartHandler, defaultStreamHandler } from '@tanstack/react-start/server'

import { withSecurityHeaders } from './security-headers'

const handler = createStartHandler(defaultStreamHandler)

export default createServerEntry({
  async fetch(request, ...rest) {
    return withSecurityHeaders(await handler(request, ...rest))
  },
})
