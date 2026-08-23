# UsageBar

![UsageBar popover showing ChatGPT and Claude usage](docs/screenshot.png)

UsageBar is a local-only macOS menu bar utility that shows remaining usage for two AI subscriptions:

- **Blue upper bar:** ChatGPT Codex/agentic allowance.
- **Red lower bar:** Claude’s rolling five-hour subscription allowance.

ChatGPT uses the most constrained general window exposed by its usage response. Claude’s compact bar and popover headline deliberately use the five-hour session; its weekly and model-specific limits remain visible as separate rows.

Claude’s five-hour and weekly limits have independent notification cycles. Reaching either general window can notify you that further use will draw from usage credits, with the specific window and reset time in the alert.

## Scope

OpenAI does not expose a supported API for every ordinary ChatGPT model/message cap. The ChatGPT bar therefore tracks the Codex/agentic allowance associated with usage credits, not every normal ChatGPT conversation limit.

Both providers expose rolling windows rather than a synthetic daily quota. Click the bars to see the exact reset time for every returned window.

## Privacy

UsageBar runs locally and sends read-only usage requests only to:

- `https://chatgpt.com/backend-api/wham/usage`
- `https://api.anthropic.com/api/oauth/usage`

It reuses CLI-owned OAuth credentials from `~/.codex/auth.json` and `~/.claude/.credentials.json`. If Claude’s file credential is missing or expired, startup or an explicit Refresh can request macOS Keychain access to `Claude Code-credentials`; macOS controls the one-time authorization prompt. UsageBar never stores, logs, or refreshes OAuth tokens and never calls credit-consumption endpoints.

These usage endpoints are private and can change. If authentication expires, run `codex login` or `claude /login`, then click Refresh.

## Build and install

Requirements: macOS 14+, Xcode/Swift 6.

```bash
swift test
./Scripts/build-app.sh
./Scripts/install-user.sh
```

The app is installed at `~/Applications/UsageBar.app`. It has no Dock icon. Enable notifications and Launch at Login from the popover.

## Uninstall

Quit UsageBar, disable Launch at Login, then remove `~/Applications/UsageBar.app`.
