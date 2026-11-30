# D. Initial Domain Data Ownership Matrix

Entity **groups** only (not tables; no schema yet). "Owner" is the only domain allowed to write. "Readers" read through the owner's interface, an event, or a read model, never a direct table join.

Columns: Group | Owner | Readers | Sensitivity | Notes. Sensitivity: **PII**, **FIN** (financial), **CLIN** (clinical), **SEC** (security), **OPS** (operational).

## Platform and identity
| Entity group | Owner | Readers | Sens. | Notes |
|---|---|---|---|---|
| Tenant, Branch, BranchSettings | D02 | all | OPS | tenant_id root |
| Outbox, Inbox, IdempotencyKey, SequenceCounter, DomainEventRegistry | D02 | kernel only | OPS | kernel, not business data |
| AuditLog (security and financial) | D02 | D03 (admin read), D20 | SEC | append-only |
| TenantSubscription, Plan, Entitlement, FeatureFlag | D02 | all (entitlement check) | FIN | SaaS side |
| PlatformInvoice, PlatformPayment | D02 | platform admins | FIN | never mixed with D08 |
| User, Credential-of-login (password hash), Session, RefreshToken, MFA | D01 | D03 | SEC | |
| MobileDevice (app install, key binding) | D01 | D06 | SEC | for dynamic QR |
| Role, Permission, RoleAssignment, ApprovalPolicy | D03 | all (check) | SEC | |
| FileObject metadata | D02 [P] | owners reference | PII | M-22 |

## People and sales
| Entity group | Owner | Readers | Sens. | Notes |
|---|---|---|---|---|
| Person (shared identity record: name, contact) | D05 [P] | D04, D14, D18 via interface | PII | one person, many roles (M-10) |
| Lead, LeadActivity, Pipeline | D04 | D20 | PII | |
| MarketingConsent | D04 | D19 | PII | |
| Member, MemberProfile, EmergencyContact, Waiver | D05 | D06, D07, D13 | PII | |
| MembershipPlan, Membership, MembershipFreeze, MembershipTransfer | D05 | D06, D08, D13, D20 | FIN/OPS | |
| EntitlementSnapshot (derived) | D05 | D06, D22 | SEC | feeds edge |
| Employee, Contract, Position | D18 | D14, D03 | PII/FIN | |
| Shift, AttendanceRecord, LeaveRequest | D18 | D14, D20 | PII | |
| PayrollRun, PayrollLine, Payslip | D18 | D09 (event) | FIN/PII | |
| TrainerProfile, Certification, Availability, ClientAssignment | D14 | D13, D15, D16 | PII | |
| CommissionRule, CommissionStatement | D14 | D18, D09 (event) | FIN | |

## Operations and access
| Entity group | Owner | Readers | Sens. | Notes |
|---|---|---|---|---|
| Resource (room, court, locker, zone), Equipment, Closure | D24 | D13, D07 | OPS | proposed domain |
| ClassDefinition, ClassSession, Booking, Waitlist | D13 | D05, D14, D20 | OPS/PII | |
| PtSession | D13 | D14, D05 | OPS | |
| EdgeDevice, GateDevice, DeviceCertificate, Heartbeat, DeviceCapability | D23 | D06, D22 | SEC | capabilities declared, not assumed |
| CredentialBinding (QR key, card UID, biometric reference) | D06 | D22 | SEC | templates stay on device where possible (X-12) |
| AccessZone, AccessRule, DenyList | D06 | D22 | SEC | |
| AccessEvent | D06 | D07, D20 | SEC/PII | |
| AntiPassbackRecord | D06 | D22 | SEC | |
| CheckIn | D07 | D13, D20 | PII | distinct from AccessEvent |
| Visitor, DayPass, ShiftSession (front desk) | D07 | D08, D20 | PII/FIN | |
| SyncEnvelopeLog, DeviceSequence, DeadLetter, Quarantine | D22 | D23, ops | OPS | no business data ownership |

## Money, stock and commerce
| Entity group | Owner | Readers | Sens. | Notes |
|---|---|---|---|---|
| Invoice, InvoiceLine, CreditNote | D08 | D09 (event), D20 | FIN | |
| Payment, PaymentAllocation, Refund | D08 | D09, D20 | FIN | |
| ProviderPaymentEvent | D08 | D08 only | FIN/SEC | stored verbatim, deduplicated |
| InstallmentPlan, RecurringBillingSchedule | D08 | D05 | FIN | |
| ExchangeRate, TaxRate, TaxCode, CurrencyRounding | D08 | D09, D10, D12 | FIN | immutable once used |
| Discount, Promotion, PriceList | D08 [P] | D10, D05 | FIN | M-12 |
| ChartOfAccounts, FiscalPeriod | D09 | D08, D18 | FIN | |
| JournalEntry, JournalLine, PostingRule | D09 | D20 | FIN | immutable |
| Sale, SaleLine, RegisterSession, CashMovement | D10 | D08, D11, D20 | FIN | |
| Product, ProductVariant, Barcode | D11 | D10, D12 | OPS | |
| StockMovement (ledger), StockLevel (derived), StockCount | D11 | D10, D12, D09 (event) | FIN/OPS | |
| Supplier, PurchaseOrder, GoodsReceipt, SupplierInvoice | D12 | D11, D09 (event) | FIN | |

## Clinical and wellness
| Entity group | Owner | Readers | Sens. | Notes |
|---|---|---|---|---|
| ClinicalRecord, Assessment, TreatmentPlan, SessionNote, Attachment | D17 | clinicians only | CLIN | separate schema, role, encryption |
| ApprovedExerciseRestriction | D17 | D15 | CLIN-min | the only clinical contract exposed |
| ExerciseLibrary, WorkoutProgram, WorkoutAssignment, WorkoutLog | D15 | D14, D20 | PII | |
| BodyMeasurement (incl. InBody-type results) | D15 | D14, D16 | PII/health | health-data classification U-11 |
| MealPlan, FoodItem, NutritionLog, DietitianConsult | D16 | D14, D20 | PII/health | |

## Communication and intelligence
| Entity group | Owner | Readers | Sens. | Notes |
|---|---|---|---|---|
| NotificationTemplate, NotificationRule, NotificationLog, ChannelPreference | D19 | D20 | PII | |
| ReadModel / MaterializedView sets, ReportDefinition, ReportRun | D20 | D21, UI | OPS | built from events |
| AiPromptLog, AiOutput, ModelConfig, Embedding | D21 | D20 | PII/SEC | redaction; no CLIN by default |

## Coverage check (executed)
Every domain code D01–D24 appears in this document (verified by `tools/check_domain_graph.py`). Domains with no sole-owned business tables: **D22** (transport only) and **D20/D21** (derived data only). That is intentional.

## Ownership conflicts to resolve in 1B (not yet decided)
1. **Person vs Member vs Employee vs Lead identity** (M-10): proposed single `Person` owned by D05, with role-specific records. Needs approval.
2. **Discounts and promotions** owner: D08 proposed; D05 and D10 consume. Needs approval (M-12).
3. **File storage metadata** owner: D02 proposed. Needs approval (M-22).
