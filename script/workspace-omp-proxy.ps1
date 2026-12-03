$env:ANTHROPIC_TARGET_API_URL = "https://api.deepseek.com/anthropic"
Start-Process headroom -ArgumentList "proxy","--port","8787" -WindowStyle Hidden