# 0030 — Every text the user sees is a catalogued entry, read from a language pack

Status: Proposed
Date: 2026-12-01

## Context

User-facing text has no standard and no single home. On `develop` (c2602c6) it lives
in three TypeScript tables compiled into the UI (731 keys, 62 of them unused), in 22
literal strings in UI code, in 71 host error texts, in 27 sentences in
`packaging/desktop/control.mjs`, in the shell's tray menu, and in runtime text that is
shown as it arrives. Everything outside the three tables is English only. Eleven
separate functions turn an error into a sentence.

Each change adds its own wording, so one problem reads several ways (a runtime that
did not start has three sentences; a refused Shisa.AI sign-in has four) and internal
details reach the screen ("Loading Node and extensions", "gives up after 300 s and
says why"). The four languages are code, so a language cannot be added, fixed or
replaced without a new build.

## Decision

- Every text the user can see has an entry in one catalog, under a stable id. The
  catalog records which codes lead to a message and which button comes with it. Code
  refers to texts only by id; no layer passes a sentence to be shown.
- Messages (errors, notices, progress, questions) follow one writing standard. A new
  or changed message is a reviewed change to the catalog.
- Translations are language packs: data files outside the code, one per language,
  keyed by catalog id. The languages shipped with the app are packs of the same
  format. A pack can be added or replaced without a new build.
- The host, `control.mjs` and the shell return codes and parameters, never sentences.
  The runtime's own text is shown only under Details, never as the main sentence.

The standard, the catalog format, the pack format and the order of work are in
[`../design/messages.md`](../design/messages.md).

## Does not mean

- Not every runtime or provider code gets its own message. Codes the catalog does not
  name fall back to the general message for their scope, with the original text under
  Details.
- It does not change where errors are shown; scopes and slots stay as
  [0017](0017-errors-at-their-scope.md) and the host design say.
- It does not translate the agent's replies. The reply language is a runtime setting
  and is not part of a language pack.
- Language packs carry text only. They contain no code and cannot change behaviour.
