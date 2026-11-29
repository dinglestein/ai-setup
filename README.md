# ai-setup

My AI coding setup as code: the instructions every agent gets, Claude Code settings and hooks, Codex, Zed and VS Code configs, PowerShell shortcuts, the skills I use, and two scripts that copy all of it onto a new machine or snapshot it back.

Windows-first (PowerShell), but the scripts also run under `pwsh` on macOS and Linux.

## What's in it

| Path | What |
| --- | --- |
| `agents/CLAUDE.md`, `agents/AGENTS.md` | Global instructions: pnpm, Vitest, Svelte 5, progressive enhancement, container queries, modern CSS and web APIs, easing rules, browser-testing workflow |
| `claude/settings.json` | Claude Code: Concise output style, hooks (Prettier after every edit, a sound when a turn ends), plugins and marketplaces, per-model effort, workflows on |
| `codex/config.portable.toml` | Codex model, reasoning effort and plugins (portable parts only) |
| `zed/settings.json` | Zed, with custom OpenAI-compatible providers |
| `vscode/` | VS Code settings, MCP servers, keybindings, Copilot instructions |
| `powershell/` | `cc` (Claude, no permission prompts), `ccp` (plan mode), `ccr` (resume), Tab accepts inline predictions |
| `skills/` | My own skills |
| `skills.sources.json` | Every third-party skill and plugin I use, with its source repo and licence |
| `install-skills.ps1` | Installs those third-party skills from their repos |
| `capture.ps1`, `apply.ps1`, `lib/` | Snapshot this machine into the repo, or apply the repo to this machine |

Third-party skills are listed, not copied: credit and updates stay with their authors.

## Use it

```powershell
git clone https://github.com/dinglestein/ai-setup
cd ai-setup
.\apply.ps1 -DryRun        # preview; changes nothing
.\apply.ps1                # apply (everything it overwrites is backed up first)
.\install-skills.ps1       # third-party skills
```

`apply.ps1 -Only claude,skills` or `-Skip vscode` to take part of it. Quit Claude Code, Codex, Zed and VS Code first.

## How the scripts keep secrets out

- `capture.ps1` replaces every API key or token it finds with a `__SECRET:name__` placeholder and writes the real values to `secrets.local.json`, which is gitignored. `apply.ps1` fills the placeholders back in from that file.
- Absolute home paths become `__HOME__` tokens and are rewritten for whoever applies them, so machines with different user names share one config.
- Before committing, `capture.ps1` checks every file for captured secret values and common token shapes, and refuses to commit if it finds one.
- Skills named in `skills.exclude.txt` are never captured.

## Notes

- The Stop hook plays `~/Documents/very-talented.wav`; point it at any `.wav` or delete the hook.
- Plugins: [loop-agents](https://github.com/dinglestein/loop-agents) (mine: live progress for multi-agent workflow loops), [unslop](https://github.com/heydamir/unslop), [rea-video](https://github.com/JuneYaooo/rea-video), [CLI-Anything](https://github.com/HKUDS/CLI-Anything).

## License

MIT for the scripts and my own skills and config. Third-party skills and plugins keep their own licences.
