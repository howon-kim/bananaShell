# Printed when a Claude session starts, which adds it to what Claude knows.
command -v banana >/dev/null 2>&1 || exit 0
cat <<'TEXT'
This terminal is bananaShell, which keeps the user's API keys in the macOS Keychain. The `banana` command reaches it:
- `banana keys list` shows the names of saved keys, never their values.
- `banana keys add --name "OpenAI" --service OpenAI` opens a window where the user enters the key. To save one that is already in a file: `banana keys add --from .env --var OPENAI_API_KEY`.
- `banana keys run "OpenAI" --env OPENAI_API_KEY -- npm start` runs a command with the key in its environment, once the user allows it.
Use these when the user wants to save or use an API key. Don't ask for a key in chat, put one in a command, or run something that prints one. `add` and `run` wait for the user, so give them the longest timeout; run servers in the background.
TEXT
