# Simplified Technical English: writing rules for instructions and documentation

This file gives the writing rules that this skill set takes from ASD-STE100 Simplified Technical
English (STE), issue 9 (January 2025). STE is a controlled language for technical documentation.
Its purpose is text that a reader understands on the first read. Many readers of technical text
are not native English speakers, and translation tools read the text too.

This file is a summary in the words of this skill set, with its own examples. It is not the
standard, and ASD did not approve it. ASD owns the standard and its dictionary, so this file
copies neither. A number in parentheses, such as (5.1), points to a rule in the standard. "GR"
points to one of its general recommendations. The standard is free of charge from ASD at
<https://www.asd-ste100.org>.

## ⛔ Hard Rules

These rules bind in every context: the main conversation, subagents, and every workflow stage.
For text in scope, they beat the conventions of the repository and the softer advice in
`writing-style.md`.

1. **The type of text decides, never its size.** Text in the scope table follows this file. A
   short README section and a two-step answer in chat are in scope, and so is a long guide.
2. **Each instruction sentence is in the imperative form and has a maximum of 20 words.** Write
   one instruction in each sentence. Two actions can share a sentence only when the reader does
   them at the same time. A step can have a second sentence that gives the result or the limit
   (5.1, 5.2, 5.3).
3. **A descriptive sentence has a maximum of 25 words. A paragraph has a maximum of six
   sentences** (6.3, 6.6).
4. **Use the active voice and name the actor.** The passive voice is permitted only in a
   description, and only when the actor is unknown (3.6).
5. **Write full sentences.** Do not use contractions. Do not omit the subject, the verb, or an
   article to make a sentence shorter. Do not use the semicolon (4.2, 4.5, 8.1). An item in a
   list can be less than a full sentence (4.3). The same is true for a table cell and a label.
   Do not change a line that has a fixed format from a template.
6. **Use one word for one thing, and one meaning for one word** (1.11, 9.2, 9.4).
7. **Never say that a text conforms to STE.** The standard has a dictionary of approved words,
   and this skill set does not have that dictionary. Say "follows the STE writing rules". Do not
   say "STE-compliant" or "written in STE".
8. **The hard bans in `writing-style.md` stay in force.** For text in scope, this file replaces
   four pieces of advice there: "vary sentence length", "vary how items open", "fragments are
   fine", and "contractions are fine".
9. **These rules are not a reason to rewrite old text.** Apply them to the text that you write
   or change. Old text that breaks a rule does not permit new text to break it. This rule does
   not stop a change that the task or a different rule requires.
10. **A limit never removes content.** If a sentence or a paragraph is too long, divide it. Do
    not omit a fact, a warning, a record, or a question that a different rule requires.

**Self-check**: before you send text in scope, ask these questions. Is each instruction
sentence a command of 20 words or fewer? Is each other sentence complete, active, and 25 words
or fewer? Does each thing have one name?

## Scope

`writing-style.md` applies to all text. This file adds rules for the text in the first three
rows.

| Text | This file |
|------|-----------|
| Instructions and procedures: steps that a user or an agent must do. The steps can be in a chat reply, a README, a runbook, a skill file, a handoff, a PR, or a ticket. | In scope: all sections |
| Documentation: text that describes how a thing works. READMEs, guides, reference files, changelogs, and new text in skill and rule files. | In scope: all sections but "Procedures" |
| PR descriptions, ticket descriptions, commit message bodies, and the findings in a review report | In scope: the same as documentation. Steps in them follow "Procedures" |
| Implementation plans, the other outputs of the `system-architect` skill, and their working records (plan notes, the findings of a plan review panel, progress checkpoints) | Not in scope |
| Chat replies that explain or discuss | Not in scope. Steps in a chat reply are in scope |
| Code comments and docstrings | Not in scope |
| Marketing copy | Not in scope |
| Code, commands, identifiers, log output, and quoted text | Not in scope. Do not change them |
| Titles, headings, and commit subject lines | Only Hard Rule 6 applies |

## Words

The standard permits the words in its dictionary and the technical terms of the subject field
(1.1). This skill set does not have the dictionary. The rules below do not need it.

- Use the simple, common word, with the meaning that most readers learn first. Write "start",
  not "initiate". Write "use", not "utilize".
- You can use the technical terms of the field as nouns and as verbs (1.5, 1.12). The standard
  names computer science as a field. Examples: repository, endpoint, container, deploy, compile,
  commit.
- Use the term that the project already uses for a thing (1.8). Do not use a second term for
  the same thing (1.11). If the code says `worker`, do not write "job runner" in the next
  paragraph.
- Do not use slang or team jargon as a term (1.10). Write "delete the cache", not "nuke the
  cache". Write "the build fails", not "the build is red".
- Use a verb to describe an action, not a noun (3.7). Write "after the build completes", not
  "after completion of the build".
- Do not make a phrasal verb when one verb gives the meaning (9.3). Write "find", not "figure
  out". Write "remove", not "get rid of". A phrasal verb that is a technical term of the field
  stays: "log in", "roll back", "check out a branch" (1.12).
- Write a maximum of three words in a group of nouns (2.1). Divide a longer group with "of",
  "for", or "that". Write "the handler for failures of the token refresh", not "the token
  refresh failure handler". A name that the project or a product gives stays as it is (2.2).
- Do not use Latin abbreviations. Write "for example", "that is", and "and so on" (GR-6).
- Keep the word "that" after verbs such as "make sure" and "show" (GR-1). Write "The log shows
  that the job failed".
- Make sure that a pronoun can refer to only one thing. If "it" or "this" can refer to two
  things, write the noun again (GR-3, GR-4).
- Use American English spelling, unless the project uses a different spelling (1.14).

## Verbs

- Use only six verb forms (3.2, 3.3). The forms are the infinitive, the imperative, the simple
  present, the simple past, the simple future, and the past participle as an adjective.
- Do not use the perfect tenses or the progressive tenses (3.2, 3.4). Write "The job failed",
  not "The job has failed". Write "while the server runs", not "while the server is running".
- Do not use the "-ing" form of a verb, unless it is part of a technical term (3.5). "Logging",
  "load balancing", and "rolling update" are technical terms. Write "when you run the
  migration", not "when running the migration".
- A past participle that shows a condition is an adjective, not the passive voice (3.3). "The
  file is locked" is correct.
- Use one of these methods to change a passive sentence to an active sentence (3.6):
  - Put the actor first. Write "The scheduler starts the job", not "The job is started by the
    scheduler".
  - In a procedure, use the imperative. Write "Restart the service", not "The service must be
    restarted".
  - When the reader is the actor, use "you". Write "You can change the limit in `config.toml`",
    not "The limit can be changed in `config.toml`".

## Sentences

- Give one topic in each sentence (4.1).
- Give the fact, not a general statement (4.1). Write "The cache keeps an entry for 60
  seconds", not "Entries stay in the cache for some time".
- Use a vertical list when a sentence has many items or actions (4.3). Put a colon at the end
  of the sentence before the list. Do not mix instructions and descriptions in one list.
- Use a word such as "and", "but", "then", or "as a result" to connect related sentences (4.4,
  6.2).
- Use an article ("the", "a", "an") or "this" or "these" before a noun where English needs one
  (4.5). Write "Open the file", not "Open file".

## Procedures

A procedure tells the reader how to do a task.

- Give each step a number when the sequence is important (5.2).
- Write each step in the imperative form (5.3).
- Do not write "you must" before the verb. The exceptions are a warning and an important
  condition (5.3).
- When a step has a condition, write the condition first, then a comma, then the command (5.4).
  Write "If the test fails, read the log", not "Read the log if the test fails".
- Put the expected result or the limit in the step, directly after the action (5.5). Example:
  "Run `npm test`. All tests must pass."
- A note gives information only (5.5). Do not put an instruction, a limit, or a requirement in
  a note. A sentence in a note has a maximum of 25 words. To do a check, remove the notes. The
  reader must be able to do the procedure without them.
- Use the same words each time the same type of step occurs (9.4).

## Warnings

This section gives the form of a warning. A warning is text for the reader. It does not replace
a rule that tells you to stop, or to ask the user, before you do the step.

- Put the warning before the step.
- Start with a word that shows the risk, for example "Warning:" (7.1).
- Then give the command or the condition (7.2).
- Then give the possible result (7.3).
- Each sentence in a warning has a maximum of 20 words (5.1).

Example: "Warning: Before you run the migration, make a backup of the database. The migration
deletes the `legacy_order` table, and you cannot restore the table without a backup."

## Descriptions

A description gives information. Do not use the imperative form in a description.

- Start each paragraph with a sentence that gives the topic of the paragraph (6.4).
- Give one topic in each paragraph (6.5).
- Give the information gradually, with one subject in each sentence (6.1).
- Use the same terms again to connect the sentences (6.2).

## How to count words

Count the words of each sentence that looks longer than 15 words. Do not write a script or a
tool to count.

- Each of these items counts as one word (8.6):
  - A number, or a number with its unit
  - An abbreviation
  - An identifier, or text in code format
  - Quoted text
  - A title or a proper name.
- A group of words with hyphens counts as one word (8.7).
- Text in parentheses counts as one word in its sentence. The text in parentheses is a second
  sentence with its own count (8.5).
- A colon before a vertical list is the end of the sentence. Each item in the list is a new
  sentence (8.4).

## Examples

A procedure, before:

> Once you've cloned the repo, the dependencies should be installed and you'll want to make sure
> the config file's been set up; after that the server can be started with the dev script, which
> also kicks off the file watcher.

After:

1. Clone the repository.
2. Install the dependencies: `npm install`.
3. Copy `config.example.toml` to `config.toml`.
4. Start the server: `npm run dev`. The command also starts the file watcher.

A description, before:

> The retry queue, which is backed by Redis and is being polled by workers every five seconds,
> has been designed so that failed jobs are retried up to three times before they're moved to the
> dead-letter list, where they'll be kept for a week.

After:

The retry queue keeps failed jobs in Redis. Each worker reads the queue every 5 seconds. A
worker tries a failed job a maximum of three times. Then the worker moves the job to the
dead-letter list. The dead-letter list keeps a job for 7 days.

## Review

A reviewer applies this file to the added and changed lines that are in scope. This section is
the only statement of the severities.

- Important: text that breaks Hard Rule 7.
- Suggestion: an instruction sentence that breaks Hard Rule 2, 4, or 5.
- No finding: each other difference from this file, and all text that is not in scope.
- A finding about a limit quotes the sentence and gives its word count.
- When a diff has no lines in scope, the reviewer records `n/a` with the reason.

A review of an uncommitted diff does not see chat replies, PR descriptions, tickets, or commit messages. For
that text, the self-check is the only control.
