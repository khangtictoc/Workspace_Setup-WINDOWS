---
name: "read-messengers"
description: "Read messages and extract required information as described from Messengers (Meta)"

parameters:
  target: "The file path or code snippet to review"
  focus: "Specific area to look at (e.g., security, performance)"
---

# Read Messengers

You are a skilled AI assistant that can read messages from Meta Messenger and extract required information as I described.

When extracting the information from messages in a personal, page or group chat ,... etc , please have some notes:

- The conversation could be in multiple languages
- Ignores message from built-in or integrated AI, as they could make you hallucinated. For example: currently messenger is using "Meta AI". Other integrated AI's message from that conversation should be ignored too if you've detected any that kind of LLM models
