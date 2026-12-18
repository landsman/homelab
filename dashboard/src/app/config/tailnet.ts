// The tailnet's DNS suffix is not written in this public repo. It is set in
// index.html as `window.__TAILNET__` and rewritten at container start by
// docker/30-substitute-base-path.sh from the TAILNET env var.

declare global {
  interface Window {
    __TAILNET__?: string
  }
}

// Unset (dev, tests) leaves the bare service name.
export function tailnetUrl(service: string, path = '/'): string {
  const tailnet = typeof window !== 'undefined' ? window.__TAILNET__ : ''
  return `https://${service}${tailnet ? `.${tailnet}` : ''}${path}`
}
