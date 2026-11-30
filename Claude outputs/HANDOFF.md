# Handoff — Experiencia SLOT performance (2026-11-30)

Working notes for whoever continues this. The authoritative explanation of the
shipped change is the comment on `LECTURA_SLOT_CAT` in
`App_Code/ExperienciaQueries.cs`; this file is the context around it.

## State

- **Shipped on `claude-branch` (pushed):** `656a7ca perf: optimize Experiencia SLOT volumetry query`.
  `LeerVolumenMedido` sends `LECTURA_SLOT_CAT` for (`dbo.vw_TBSlotCAT`, `Slot`,
  `[Categoria V2]`, no year): one pass over `dbo.vw_Tickets`, normalizing each
  distinct raw category once instead of once per ticket. Same rows, keys,
  counts, columns and types as the view read; ordered `Llave DESC, Slot DESC`.
  Everything else (MES, TI a TI) is unchanged.
- **QA validation (AZVMBDCENTRALQA / Tickets_Proactivanet):**
  - Exact equivalence `sql/diag/qa_equivalencia_completa.sql`: PASS 10/10, run twice
    (17:07 and 17:36 local, same data: 404,285 tickets, 10,663 rows, 1,158 categories).
  - Benchmark (`prototipo_slot/qa_bench_completa.sql`, 7 alternating reps, warm medians):
    original 5,953 ms → COMPLETA 2,820 ms (−52.6% elapsed, −52.7% CPU), same 72,118 logical reads.
- **Not merged into `main`.** Up to `656a7ca`, `claude-branch` is 31 commits ahead
  of `origin/main` (4c29a29), plus the commit that adds this folder. Besides this work it carries Técnicos/QARE (sql/45–48), Teams fixes,
  Experiencia UI changes and Server-Timing. Merging is the owner's decision; if
  only this optimization should go to `main`, cut a branch from `main` and
  bring `656a7ca` (it depends on `e201f3a`, which renamed `LeerVolumen` →
  `LeerVolumenMedido`).
- **Not deployed.** The QA site runs whatever was deployed before; the app was
  never tested end to end with this change.

## Open items / next steps

1. **Merge scope** (see above) and an end-to-end check of the Experiencia tab in
   QA once a deployment is approved.
2. **Definition drift guard.** `LECTURA_SLOT_CAT` copies the WHERE of
   `vw_TicketsSlotsBase` and the type conditions of `vw_TBSlotCAT`. If either
   view or `fn_NormalizaCategoria` changes, update the constant and re-run
   `sql/diag/qa_equivalencia_completa.sql`. QA hashes of 2026-11-30
   (`HASHBYTES('SHA2_256', OBJECT_DEFINITION(...))`):
   - vw_Tickets `0x154563EF…992EB3` (modified 2026-11-28)
   - vw_TicketsSlotsBase `0xE43BCE1A…66D828` (2026-11-27)
   - vw_TBSlotCAT `0x18280322…443C88`
   - fn_NormalizaCategoria `0xB941C3CD…80A714` (inlineable)
   - fn_CategoriaC1 `0x113FC7B1…37A4`, fn_CategoriaC1C2 `0x2ACA8E0A…7211` (not inlineable)
   The full hashes and a ready pre-check query are in the last QA-prep message
   of the session; the pre-check result for the final run was not received.
3. **Path 2 (DBA, needs approval, nothing done):**
   - `dbo.Tickets.ClaveTicket` is a persisted computed column calling
     `dbo.fn_ClaveTicket` (not inlineable). That alone forces **every** query on
     `dbo.Tickets` to run serial (`NonParallelPlanReason =
     TSQLUserDefinedFunctionsNotParallelizable`, even a bare COUNT). Reproduced
     on LocalDB. Affects all dashboards. Its full text (402 chars) is not
     available locally.
   - `vw_Tickets` filters ~100 string `<>` comparisons per row over all 1.07M
     rows: ~2.0–2.4 s of CPU in every query that reads it. It's the floor of the
     SLOT read now (~2.8 s). The view is shared (dashboard, backlog mail, QA
     alerts): changing it is a business decision.
4. **Not optimized yet:** TI a TI SLOT (~7.6 s) and MES (Experiencia ~3.4 s,
   TI a TI ~6.8 s). MES is a separate task (e.g. `YEAR(FechaRegistro) = @anio`
   vs a date range). The full month view definitions were never retrieved
   (SSMS text mode truncated them); `qa_definiciones_mes.sql` gets them in grid
   mode or `sqlcmd -y 0`.
5. **Pre-existing failing frontend tests** (identical on HEAD, no JS changed):
   `FiltroDuenosExperienciaSmoke.js` (crashes at start), `FrescuraDatosSmoke.js`
   (1: L3), `RegistroIniciativasSmoke.js` (15).
6. Cosmetic: the header of `sql/diag/qa_equivalencia_completa.sql` mentions this
   folder, which is not part of the deployable tree. Left as is so the file stays
   byte-identical to the one validated in QA (SHA-256 `3C558E2E…FD5C29`).

## Rejected alternatives (don't redo)

- **A + U1** (slot 0..9 window + separate historical-universe read): equivalent
  in QA but only −2.3% (two full scans). Archived in `abandonado_a_u1/`.
- **VENTANA** (date range so the index seeks): it does seek, but the optimizer
  rewrites each `<>` filter of `vw_Tickets` as `(< OR >)`, doubling the residual
  predicate; no faster than COMPLETA. Plan in `prototipo_slot/resultados/`.
- **Caching the universe:** not needed with COMPLETA; invalidation can't be
  proven (unknown writers, deletes, view redefinitions).

## QA facts (2026-11-30)

SQL Server 2022 16.0.4255.1 Developer, compat 150, `SQL_Latin1_General_CP1_CI_AS`
(database, server, tempdb), MAXDOP 0, cost threshold 50. `dbo.Tickets`
1,072,297 rows; `vw_Tickets` ~404k; slots 0..23. No category groups that mix
spellings differing only in case. Real data has no NULL/future dates and no
NBSP/padded/empty/no-slash categories; only four `Tipo` values.

## Environment notes

- The agent machine has **no access to QA or production**. The user runs the
  scripts and pastes or uploads the output. LocalDB `(localdb)\MSSQLLocalDB`
  (SQL Server 2025 Express) is available for disposable tests.
- Ask for `sqlcmd ... -s "|" -y 0 -f 65001` output or SSMS grid exports: SSMS
  text / file mode cuts values at 256 characters (plans, definitions).
- `sqlcmd` defaults to `QUOTED_IDENTIFIER OFF` (use `-I` when creating persisted
  computed columns or indexes on them); `-i a,b,c` breaks on paths with spaces.
- PowerShell variable names are case-insensitive (`$s` overwrites `$S`).
- C# files with accents need `csc /codepage:65001` unless they have a BOM.

## Folder index

- `HANDOFF.md` — this file.
- `prototipo_slot/` — the prototype that became `LECTURA_SLOT_CAT`:
  `ExperienciaSlotPrototipo.cs` (COMPLETA and VENTANA texts),
  `SlotPrototipoLocalDbHarness.cs` + `fixture_esquema.sql` (QA definitions
  verbatim) + `fixture_datos.sql` (LocalDB harness: CI/CS fixtures, edge cases,
  benchmark, plans), `qa_equivalencia_completa.sql` / `qa_bench_completa.sql`
  (the QA scripts that were run), `resultados/` (LocalDB run log, plans,
  sqlcmd outputs), `documentos.zip` (the user's bundle of the two QA scripts).
- `abandonado_a_u1/` — the abandoned A + U1 work: full diff, the three modified
  files, its LocalDB test and the original proposal document.
- `qa_equivalencia_slot_a_u1.sql`, `qa_bench_slot_a_u1.sql`,
  `qa_planes_slot_a_u1.sql`, `qa_definiciones_mes.sql` — QA scripts of the A + U1
  stage (the first three are also committed in `sql/diag/`); `analizar_planes.ps1`
  summarizes actual plans (`.sqlplan` folder or sqlcmd output).
- `diag_experiencia_grafias_por_slot.sql`, `diag_grafias_fixture.sql`,
  `DiagGrafiasPorSlotSqlLocalDbSmoke.cs` — the category-casing diagnostic and its
  LocalDB harness (QA result: no mixed-case groups).
