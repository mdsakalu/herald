# Herald — macOS Notification CLI

Herald sends macOS notifications from the command line using the modern `UNUserNotificationCenter` API. AI coding tools can use it to notify users or ask questions via system notifications.

## Installation

```bash
make install
# or: ./scripts/install.sh
```

## Quick Reference

### Send a notification (fire-and-forget)

```bash
herald --message "Build complete" --timeout 5 --sound default
```

### Open a URL or file when clicked

```bash
herald --message "Release notes ready" --on-click "open:./README.md" --timeout 30
```

### Ask a yes/no question (blocks until response)

```bash
herald --message "Deploy to staging?" --actions "Yes,No" --timeout 300 --json
```

### Ask for text input

```bash
herald --message "Describe the issue" --reply "Type here..." --timeout 300 --json
```

### Text input + action buttons (both together)

```bash
herald --message "Review this PR?" --reply "Comments..." --actions "Approve,Reject" --timeout 300 --json
```

## Guidance for Agents

- Use Herald for user-facing status updates, approval gates, and short feedback requests.
- Prefer `--json` whenever your next step depends on the user's response.
- Set a nonzero `--timeout` for blocking prompts so the agent can recover if the user is away.
- Keep action labels short and concrete; they render better and are easier to branch on.
- Use `--level passive` for FYI notifications and `active` or higher only when you need attention.
- Use `--thread` for related notifications and `--id` when you want later sends to replace earlier ones.

## CLI Flags

| Flag | Type | Default | Description |
|------|------|---------|-------------|
| `--message` | String | stdin | Notification body |
| `--title` | String | "Herald" | Title text |
| `--subtitle` | String | — | Subtitle text |
| `--reply` | String | — | Enable text input; value = placeholder |
| `--actions` | String | — | Comma-separated buttons (max 10) |
| `--on-click` | String | — | Body click action, currently `open:<url-or-path>` |
| `--timeout` | Int | 0 | Auto-dismiss seconds (0 = sticky) |
| `--sound` | String | — | "default", "none", "critical", "critical:VOL", or sound name |
| `--image` | String | — | Attachment path (`png`, `jpg`, `jpeg`, `heic`, `heif`, `tif`, `tiff`, `bmp` only) |
| `--thread` | String | — | Thread ID (visual grouping) |
| `--level` | Enum | active | passive/active/timeSensitive/critical |
| `--relevance` | Double | — | Stack priority (0.0–1.0) |
| `--badge` | Int | — | App badge number |
| `--id` | String | auto | Notification ID (for update/replace) |
| `--json` | Flag | false | JSON output |

## JSON Response Format

When using `--json`, herald outputs:

```json
{
  "id": "3F2A9C1E-7B44-4D0A-9E55-2C1B8D6A0F11",
  "activationType": "actionClicked",
  "activationValue": "Yes",
  "activationValueIndex": 0,
  "deliveredAt": "2026-03-11T16:30:00Z",
  "activationAt": "2026-03-11T16:30:05Z",
  "userText": null
}
```

### activationType values

| Value | Meaning |
|-------|---------|
| `actionClicked` | User clicked a button |
| `defaultActionClicked` | User clicked the notification body |
| `replied` | User submitted text input |
| `dismissed` | User dismissed the notification |
| `timeout` | Auto-dismissed after timeout |
| `closed` | Process received SIGINT/SIGTERM |

`id` is the notification's identifier (`--id`, or the generated UUID). A waiting herald only reports responses to its own notification.

## Notification Management

```bash
herald request-permission --json # Prompt; exits 2 if denied or unavailable
herald list --json              # List all notifications
herald remove --id <id>         # Remove by ID
herald remove --all             # Remove all
```

## Common Patterns for AI Agents

### Decision gate
```bash
result=$(herald --message "Proceed with refactoring?" --actions "Yes,No" --timeout 300 --json)
# Parse activationValue to decide next step
```

### Collect feedback
```bash
result=$(herald --message "Any concerns?" --reply "Type feedback..." --actions "Looks good,Needs changes" --timeout 600 --json)
# Check activationValue for button, userText for typed feedback
```

### Background notification
```bash
herald --message "Tests passed (42/42)" --title "CI" --timeout 5 --sound default --level passive
```

### Open docs from a notification click
```bash
herald --message "Build log ready" --on-click "open:https://example.com/builds/123" --timeout 30 --level passive
```

### Pipeline notification
```bash
echo "Deploy complete: 3 services updated" | herald --title "Deploy" --timeout 10 --sound default
```
