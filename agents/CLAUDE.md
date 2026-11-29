# Global Claude Code Preferences

- Use pnpm, not npm
- Prefer types over interfaces
- When writing tests, use Vitest not Jest
- Keep PR descriptions concise: summary + test plan only
- Don't use Tailwind unless specifically requested
- Prefer Svelte 5 over React and other JavaScript frameworks unless specifically requested
- Use Context7 MCP to get proper library documentation
- Use Google Developer Tools MCP for debugging
- Focus on modern browser solutions for HTML CSS and JS which degrade gracefully and use progressive enhancement approach with fluid design container queries
- Always optimize for performance at the end after everything working cohesively as we both concur

## Core Philosophy
- Modern browser-first solutions with graceful degradation
- Progressive enhancement always
- Fluid design using container queries over breakpoints
- Optimize for performance only after everything works cohesively
- Never use Tailwind CSS
- Never use purple colors unless explicitly requested

## When compacting, always preserve:
- Current file paths being edited
- Test failure messages
- Architecture decisions made this session

## Testing
- Use Vitest when complexity is higher

## Browser Testing
- Use the `agent-browser` CLI for all agent-driven browser testing, UI verification and web automation
- Playwright MCP (`@playwright/mcp`) is the backup only: use it when `agent-browser` is not installed, errors out, or can't do the step, and say that you fell back
- Core loop:
  1. `agent-browser open <url>`
  2. `agent-browser snapshot -i` to get interactive elements with refs (`@e1`, `@e2`)
  3. `agent-browser click @e1` / `agent-browser fill @e2 "text"` to interact by ref
  4. Re-snapshot after every navigation or DOM change, because refs go stale
  5. `agent-browser close` when finished
- Keep snapshots small: `snapshot -i -c`, scope with `-s "#selector"`, limit depth with `-d <n>`
- Take a screenshot (`agent-browser screenshot <file>.png`) only when the visual layout itself is what's being checked
- Run `agent-browser --help` or `agent-browser skills get core` for the full command reference
- Existing project test suites (Vitest, `@playwright/test` specs) still run with their own runners
- Obscura (`obscura`, lightweight Rust/V8 headless engine, ~30 MB vs Chrome's 200+) is the first pick for quick, read-only checks: does a page load, its title/text/links, a JS value, a rough screenshot
  - `obscura fetch <url> --eval "document.title"`, `--dump text|links|markdown|html`, `-s page.png`, `--wait-until networkidle0`
  - Local servers need `--allow-private-network` (it blocks localhost/LAN by default)
  - Not Chromium: no import maps (module scripts that use them won't run), long-tail CSS and WebGL may differ. Anything interactive (click, fill, sign-in), JS-app behaviour, or exact layout/modern-CSS checks stays on `agent-browser`
  - Never use the `-stealth` build or its anti-detection features
- Chrome DevTools tooling stays the choice for performance traces, Lighthouse and network/console debugging

## Modern CSS Techniques
Use these where appropriate, with polyfills noted when needed for production:
- CSS Nesting (native)
- `:has()` selector
- Subgrid
- Container queries (`@container`)
- `nth-child` of selector type
- `:user-valid` / `:user-invalid`
- `:focus-within` / `:focus-visible`
- Relative colors (`oklch`, `color-mix`)
- Scroll snapping
- `color-contrast()`
- Scroll state queries
- Anchor positioning
- Popover API
- Style queries
- CSS functions (`sign()`, `abs()`, `round()`, etc.)
- Customizable `<select>`
- `@starting-style`
- Invokers
- Scroll timeline animations
- View Transitions (cross-document and same-document)
- Anchor scope
- `font-family: math`
- `scrollbar-color`
- `@scope`
- `view-transition-class`
- `content-visibility`
- `print-color-adjust`
- Single stop color gradients
- `contenteditable="plaintext-only"`

## Animation Easing — Quick Decision

1. **Is this element entering or exiting?** → Use `ease-out`
2. **Is an on-screen element moving?** → Use `ease-in-out`
3. **Is this a hover/color transition?** → Use `ease`
4. **Will users see this 100+ times daily?** → Don't animate it
5. **Is this a drag or interruptible gesture?** → Use a spring
6. **Is the element large (drawer)?** → Bigger size = longer duration
7. **Is this an exit animation?** → Make it faster than the entrance

## Modern HTML
- `<link rel="dns-prefetch">` / preload / prefetch / preconnect
- Popover API
- Invoker commands
- `dialog.requestClose()`

## Modern JavaScript & Web APIs
- `document.caretPositionFromPoint()`
- Event Timing API
- Invoker commands
- `scrollend` event
- `Atomics.waitAsync()` / `Atomics.pause()`
- Same-document view transitions
- `URLPattern`
- `Uint8Array` base64 and hex conversion
- Selection composed ranges
- JSON import attributes
- `RegExp.escape()`
- `Float16Array`
- `ClipboardItem.supports()`
- Iterator helpers
- Screen Wake Lock API
- `Intl.DurationFormat`
- `Promise.try()`
- `AbortController`
- Streaming fetch response handling
- `PerformanceObserver`
- Long Tasks API
- `ResizeObserver` (mind loop limits)
- `IntersectionObserver`
- `MutationObserver` (use sparingly, mind cost)
- Web Workers / Service Workers
- `SharedArrayBuffer` / Transferable objects
- `OffscreenCanvas`
- WebAssembly integration
- IndexedDB
- WebRTC
- Streams API with backpressure

## Frontend Architecture Concepts
Apply these where relevant:
- Islands architecture, partial hydration, selective hydration
- Streaming SSR, concurrent rendering
- Fiber architecture, virtual DOM diffing awareness
- Memoization (avoid pitfalls), stale closure awareness
- Prevent layout thrashing, optimize critical rendering path
- Tree shaking, code splitting, dynamic import chunking, module federation
- Shadow DOM, Custom Elements lifecycle, Web Components interoperability
- CSS containment, GPU acceleration, compositing layers awareness
- Cache invalidation, stale-while-revalidate, ETag vs Cache-Control
- Priority hints, preload/prefetch/preconnect strategy
- CSP, Trusted Types, CSRF/XSS mitigation, SameSite cookies, DOM clobbering prevention
- Optimistic UI with rollback strategy
- Finite state modeling, event sourcing
- CRDT basics for collaboration, offline conflict resolution
- INP, CLS, FID, LCP — always measure
- Speculative prerendering
- Accessibility tree, ARIA live regions, pointer events
- Browser memory leak detection, detached DOM nodes, GC timing awareness

## Backend / Full Stack Concepts
Apply when working on APIs, databases, or infrastructure:
- Indexing, clustering, normalization/denormalization
- Read replicas, leader-follower, multi-leader replication
- Quorum, consensus, CAP theorem, ACID/BASE
- MVCC, snapshot isolation, WAL, checkpointing
- Consistent hashing, load balancing, connection pooling
- Materialized views, secondary/composite/covering indexes
- Bloom filter, LSM tree, B-tree awareness
- Query planner, cost-based optimizer
- Deadlock prevention, optimistic/pessimistic locking
- Dirty/phantom/skew read awareness
- CDC, logical/physical/geo-replication
- Schema evolution, schema registry, idempotency, exactly-once semantics
- Circuit breaker, throttling, rate limiting, backpressure
- Data lake vs warehouse, columnar vs row storage
- Time-series, hash, range, consistent hashing partitioning
- HTTP/3 and QUIC awareness

# graphify
- **graphify** (`~/.claude/skills/graphify/SKILL.md`) - any input to knowledge graph. Trigger: `/graphify`
When the user types `/graphify`, use the installed graphify skill or instructions before doing anything else.
