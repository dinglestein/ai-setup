---
name: new-blog-post
description: Create or update a blog post for the dinglandia-style Svelte blog workflow. Use when the user asks to add a blog post, create a new post, write a post about a topic, create a new article, or invokes `/new-blog-post ...` in a repo that stores posts at `src/routes/posts/[slug]/+page.md`, metadata in `src/lib/data/blogPosts.ts`, and OG images in `static/og/[slug].jpg`.
---

# New Blog Post

Use the repo-local workflow when it exists. Use this skill as the reusable trigger surface and fallback instructions across agents.

## Start

1. Read `docs/ai/workflows/new-blog-post.md` if it exists in the current repo. Treat it as the source of truth.
2. If the repo-local workflow is absent, read `references/workflow.md` from this skill and follow it exactly.
3. Confirm the repo matches the expected layout before editing:
   - `src/routes/posts/`
   - `src/lib/data/blogPosts.ts`
   - `src/lib/og/posts.ts`
   - `scripts/generate-og-images.js`

## Rules

- Execute steps in order.
- Append new metadata entries as the last item in `blogPosts`.
- Keep OG overrides synchronized in both required files.
- Do not use YAML frontmatter for post metadata.
- Do not hand-edit generated JPG assets.
- Report changed files and the final route path.

## Existing Post Handling

- If the requested topic already maps cleanly to an existing slug, update that post in place instead of creating a duplicate unless the user explicitly asks for a new route.
- Preserve the existing route and metadata position when updating an existing post.

## Reference

- `references/workflow.md`: bundled fallback workflow for repos that do not carry their own copy.
