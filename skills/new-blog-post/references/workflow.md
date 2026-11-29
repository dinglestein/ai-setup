# New Blog Post Workflow

Use this workflow when asked to create a new blog post, article, or `/new-blog-post [topic]`.

## Inputs

- Topic or slug candidate
- Optional constraints such as tone, length, tags, or exact title

## Outputs

1. Markdown post at `src/routes/posts/[slug]/+page.md`
2. Metadata entry appended to `src/lib/data/blogPosts.ts`
3. OG image at `static/og/[slug].jpg`

## Step 1 - Create Markdown

1. Convert the topic to a kebab-case `slug`.
2. Create `src/routes/posts/[slug]/+page.md`.
3. Start with `## Title` as the first heading.
4. Use `##` headings for top-level sections.
5. Add code blocks with language tags such as `js`, `ts`, or `css`.
6. Keep content practical, terse, and production-focused.
7. Put a strong first code block early. OG generation uses the first block.
8. End the file with:

```md
---
```

## Step 2 - Add Metadata

File: `src/lib/data/blogPosts.ts`

1. Read the end of the `blogPosts` array.
2. Add the new post as the last array item before the closing `]`.
3. Use a real caniuse feature slug when available at `https://caniuse.com/?search=<topic>`.
4. Use `"es6-module"` only if no real feature exists.
5. Set the date to today in `YYYY-MM-DD` format.

Required shape:

```ts
{
  slug: "your-post-slug",
  caniuseFeature: "feature-slug",
  title: "Post Title",
  description: "One-sentence summary for cards and metadata.",
  date: "YYYY-MM-DD",
  author: "@dinglestein",
  authorLink: "https://x.com/dinglestein",
  tags: ["Tag1", "Tag2"],
  readTime: "6 min read",
  cursorText: "Short hover label",
}
```

## Step 3 - Generate OG Image

1. Run:

```bash
node scripts/generate-og-images.js --slug=[slug]
```

2. If the first extracted code block is not good for the graphic, add matching overrides in both:

- `src/lib/og/posts.ts` in `OG_OVERRIDES`
- `scripts/generate-og-images.js` in `OG_OVERRIDES`

3. Then force-regenerate:

```bash
node scripts/generate-og-images.js --slug=[slug] --force
```

## Step 4 - Sanity Checks

1. Confirm no stale image exists in `src/routes/posts/[slug]/`. Only markdown should be there.
2. Confirm the new metadata entry is last in `blogPosts`.
3. Confirm the OG file exists at `static/og/[slug].jpg`.
4. Report created or changed files and the final route path `/posts/[slug]`.

## Non-Negotiable Rules

- Do not use YAML frontmatter for post metadata.
- Keep OG overrides synchronized in both runtime and generator files.
- Do not hand-edit generated JPG assets.
- Preserve sort behavior by appending metadata entries at the end.
