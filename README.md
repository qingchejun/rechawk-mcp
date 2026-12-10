# rechawk-mcp

Ask Claude, Codex or Cursor about the talks, classes and meetings you recorded on your Mac.

rechawk-mcp is the [MCP](https://modelcontextprotocol.io) server inside
[RecHawk, a screen recorder for Mac with audio](https://rechawk.com/) that transcribes on your Mac
while it records. Connect it once, and your AI assistant can search every recording, read
transcripts with speaker names and AI notes, and point you to the moment something was said.

![Claude answering "What did the team decide in the onboarding weekly sync?" from a RecHawk recording, with decisions, owners, due dates and the time each was said](docs/images/claude-answer.png)

*Claude desktop answering from a recorded meeting. Times come back as links: click one and RecHawk plays that moment.*

## What you can ask

- "Which talk mentioned backlinks, and what was the advice? Give me the timestamps."
- "Pull together everything this course said about attention, in order."
- "Summarize last week's calls and list what I said I'd do."
- "Play the part at 37:52."

## Works with

| Tool | How to connect |
|---|---|
| Claude desktop | RecHawk › Settings › AI Provider › Connect AI Tools › **Connect**, then click **Install** in Claude |
| Claude Code | Same button. RecHawk runs `claude mcp add` for you |
| Codex (app and CLI) | Same button. RecHawk adds it to `~/.codex/config.toml` |
| Cursor and other MCP clients | **Copy Config**, or add it by hand (below) |

```json
{
  "mcpServers": {
    "rechawk": {
      "command": "/Applications/RecHawk.app/Contents/Helpers/rechawk-mcp"
    }
  }
}
```

## Requirements

- A Mac with Apple silicon, macOS 26 or later
- [RecHawk](https://rechawk.com/download) 0.20 or later, opened once after installing. The server
  ships inside the app, so there is nothing else to install.

RecHawk is free to record and transcribe with no time limit. AI tools can read your first 5
recordings in full on the free version; [RecHawk Pro](https://rechawk.com/#pricing) lets them
read all of them.

## Tools

| Tool | What it does |
|---|---|
| `list_recordings` | Recordings by date range, title or series, newest first, with today's date for "last week" questions |
| `search_recordings` | Where something was said: the best-matching passages, each with its time and a link |
| `get_transcript` | A transcript with times and speaker names, a page at a time, or just one stretch |
| `get_notes` | The AI notes, the marks you made while listening, and the words read off slides |
| `open_in_rechawk` | Plays a recording in RecHawk from a moment |

The first four only read. `open_in_rechawk` opens the app and changes nothing.

## Privacy

- The server reads files on your Mac and never connects to the internet.
- RecHawk doesn't need to be open.
- What the AI reads goes to the company behind that tool (Anthropic for Claude, OpenAI for Codex)
  under their terms. RecHawk itself uploads nothing.
- Time links point at your own Mac: `http://127.0.0.1:47823/open?…`. The server answers them and opens
  RecHawk, so one click works even in a chat app's built-in browser. It listens on 127.0.0.1 only,
  opens only recordings that exist, and ignores requests that aren't a click or that come under
  another host name.
- When the server isn't running, links fall back to `https://rechawk.com/open#…`, which hands over to
  the app from your browser. The part after `#` never reaches the site.

## How it works

RecHawk writes one file per recording for AI tools, with the transcript as you see it in the app
(proofread, your edits and speaker names applied), plus one file saying which recordings may be read.
This server only reads those files. The format is in
[`Sources/RecHawkMCP/Format.swift`](Sources/RecHawkMCP/Format.swift):

```
~/Library/Application Support/RecHawk/ai-access.json
~/Library/Application Support/RecHawk/Sessions/<id>/ai-read.json
```

Search is keyword search (BM25). Chinese, Japanese and Korean are matched by character pairs, and the
AI is told to try synonyms and the recording's language when a search comes back thin.

## Build and test

Swift 6 and macOS (Command Line Tools are enough). No dependencies.

```sh
./build.sh                    # .build/rechawk-mcp
./test.sh                     # tests
.build/rechawk-mcp --data ~/path/to/RecHawk-data   # read another data folder
```

## Try it on Glama

[![RecHawk MCP server](https://glama.ai/mcp/servers/qingchejun/rechawk-mcp/badges/card.svg)](https://glama.ai/mcp/servers/qingchejun/rechawk-mcp)

RecHawk's [listing on Glama](https://glama.ai/mcp/servers/qingchejun/rechawk-mcp) shows every tool and its quality score.
The server reads recordings made by the RecHawk app, so it runs on your Mac rather than in the browser.

## About RecHawk

[RecHawk](https://rechawk.com/) records your screen with your Mac's sound and your microphone, with
no BlackHole or other audio driver to install. It transcribes on your Mac while it records, in 30
languages and accents, and writes notes where every point links back to what was said.

![RecHawk's New Recording page: Watch a Talk, Join a Call or In the Room, with live sound meters](docs/images/rechawk-record.png)
*Pick what you're recording, check both sound meters, start.*

![A RecHawk summary point opened to show the sentences it came from, with Listen Again](docs/images/rechawk-notes-source.png)
*Click a point in the notes to read and hear what was actually said.*

![Slides RecHawk caught from a lecture, each with its time](docs/images/rechawk-slides.png)
*Slides are saved when the screen changes, and their text is read on your Mac.*

- Recording and transcripts are free, with no time limit. Your first 5 recordings get every Pro feature.
- AI notes run on your own AI account or on a free on-device model.
- Pro is a one-time purchase: [see pricing](https://rechawk.com/#pricing).
- macOS 26 or later, Apple silicon.

[Download RecHawk for Mac](https://rechawk.com/download)

## License

MIT. RecHawk itself is a paid app with a free version: [rechawk.com](https://rechawk.com/).
