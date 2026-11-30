# Project Log: arimasgym.com

Decisions and instructions that must survive across sessions. Newest last.

## 2026-11-30 — Phase 1B acceptance condition (instruction from the project owner, verbatim)

> لا تعِد تنفيذ Phase 1B من الصفر، ولا تعتبرها مكتملة من ناحية توافق الاتصال. سجّل بند تحقق مستقلًا ضمن بوابة القبول:
> اختبار Prisma مع PostgreSQL مباشرة.
> اختبار Prisma مع PgBouncer في وضع Transaction Pooling.
> اختبار عزل المستأجرين باستخدام SET LOCAL داخل المعاملة.
> اختبار عدم تسرب سياق المستأجر بين الاتصالات المعاد استخدامها.
> اختبار Prisma Migrations وفق آلية اتصال مناسبة.
> اختبار التزامن والمعاملات وعمليات Rollback.
> اختبار سلوك الاتصالات عند انقطاعها وإعادة الاتصال.
> حالة الاعتماد المقترحة: PHASE 1B — DATABASE BASELINE VERIFIED / CONNECTION-POOL COMPATIBILITY PENDING
> يمكنك متابعة العمل على المكونات التي لا تعتمد على هذا التحقق، لكن لا تمنح اعتمادًا نهائيًا لطبقة الاتصال والأمان متعددة المستأجرين قبل اجتياز الاختبارات المذكورة.
> احتفظ بهذا النص في سجل المشروع، وأدرجه في تقرير تسليم Phase 1B حتى لا يتحول الاختبار الناجح على PostgreSQL المباشر إلى ادعاء غير صحيح بالتوافق الكامل مع Prisma وPgBouncer.

**Recorded as:** gate items PG-01..PG-07 in `docs/phase-1b/ACCEPTANCE-GATE.md`. Status: PHASE 1B — DATABASE BASELINE VERIFIED / CONNECTION-POOL COMPATIBILITY PENDING.
**Effect:** no final approval of the connection and multi-tenant security layer until PG-01..PG-07 pass with evidence. Phase 1B is not re-executed.

## 2026-11-30 22:31 — Decision on PG-05 (project owner)
- **Adopted option (a)**: SQL files remain the source of truth for migrations; Prisma remains a mirror (ADR-28). ADR-29 records the verification mechanism.
- PG-05 tests the migration mechanism and schema consistency, not Prisma executing migrations: `db/migrate.sh` tested over the migration connection; `prisma migrate diff` for drift under a documented procedure; `directUrl` documented, and adding it is not proof the connection works.
- **Unchanged:** PG-01, PG-02, PG-07 pending; PG-03, PG-04, PG-06 partial (not passed); R-02 open; R-04 not closed. The 16 clients / 3,200 transactions run proves sequence behaviour on direct PostgreSQL only, not application behaviour through PgBouncer.
- Phase 1B is not re-executed. `directUrl` is not a tested change.
- **Phase 1C is not started.** Prerequisites: M-04, M-05, M-07, M-10, M-22, and the GitHub repository for CI, plus explicit authorization. U-08 is needed before 1D. Finishing review of the file is not an authorization to proceed.

## 2026-11-30 — Earlier decisions of this date
- Phase 1A delivered; recommendations U-01..U-14 accepted except U-08 (first tenant's country, still open, blocks Phase 1D).
- Phase 1B baseline built; executed on PostgreSQL 16.15 only (78 SQL assertions, concurrency run, 2 mutation checks, 4 wrapper unit tests). Prisma and PgBouncer not yet run.
