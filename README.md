# rechawk-mcp

An [MCP](https://modelcontextprotocol.io) server that lets Claude, Codex, Cursor and other AI tools
search and read the recordings [RecHawk](https://rechawk.com) made on your Mac: talks, classes,
meetings and videos, with transcripts, speaker names, AI notes, your marks and the words on slides.

Ask things like:

- "What did we promise the client in Wednesday's meeting?"
- "Pull together everything this course said about attention, with timestamps."
- "Which talk mentioned backlinks, and what was the advice?"

Answers name the recording and the time, with a link that plays that moment in RecHawk.

## Install

You don't need to build anything. RecHawk ships this server inside the app
(`RecHawk.app/Contents/Helpers/rechawk-mcp`). In RecHawk, open
**Settings › AI Provider › Connect AI Tools** and click **Connect** next to Claude desktop,
Claude Code or Codex.

For other tools, use **Copy Config**, or add it by hand:

```json
{
  "mcpServers": {
    "rechawk": {
      "command": "/Applications/RecHawk.app/Contents/Helpers/rechawk-mcp"
    }
  }
}
```

## Tools

Nothing is changed, and nothing leaves your Mac except what the AI tool itself reads.

| Tool | What it does |
|---|---|
| `list_recordings` | Recordings by date range, title or series, newest first |
| `search_recordings` | Where something was said: best-matching passages, with time and link |
| `get_transcript` | A transcript with times and speaker names, a page at a time |
| `get_notes` | AI notes, the marks you made, and the words read off slides |
| `open_in_rechawk` | Plays a recording in RecHawk from a moment ("play the part at 37:52") |

## Privacy

- The server reads files on your Mac and never connects to the network.
- RecHawk doesn't need to be open.
- What the AI reads is sent to the company behind that AI tool (Anthropic for Claude, OpenAI for Codex),
  under their terms. RecHawk itself uploads nothing.
- Links to moments point at this Mac: `http://127.0.0.1:47823/open?…`. While the server runs it answers
  them itself and opens RecHawk, so one click works even in a chat app's built-in browser (which won't
  start other apps). It only listens on 127.0.0.1, only opens recordings that exist, and refuses requests
  that aren't a click (`Sec-Fetch-Mode`) or come under another host name.
- When no server is running, links fall back to `https://rechawk.com/open#…`, which hands over to the app
  from a normal browser. The part after `#` stays in your browser, so the site never sees which recording.

## How it works

RecHawk writes one file per recording for AI tools, and one file saying which recordings may be read
(the free version allows the first 5 Pro recordings; RecHawk Pro allows all). This server only reads
those files. The format is in [`Sources/RecHawkMCP/Format.swift`](Sources/RecHawkMCP/Format.swift):

```
~/Library/Application Support/RecHawk/ai-access.json
~/Library/Application Support/RecHawk/Sessions/<id>/ai-read.json
```

Search is keyword search (BM25; Chinese, Japanese and Korean are matched by character pairs),
so the AI is told to try synonyms and the recording's language.

## Build and test

Swift 6 and macOS (Command Line Tools are enough). No dependencies.

```sh
./build.sh                    # .build/rechawk-mcp
./test.sh                     # tests
.build/rechawk-mcp --data ~/path/to/RecHawk-data   # read another data folder
```

## License

MIT
