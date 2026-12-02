-- PG-05 criterion 4: objects that live only in SQL (Prisma cannot model them). One line per object: kind|name|detail.
SELECT 'policy|' || schemaname || '.' || tablename || '.' || policyname || '|' || cmd || ' roles=' || array_to_string(roles, ',')
  FROM pg_policies WHERE schemaname = 'core'
UNION ALL
SELECT 'rls|' || n.nspname || '.' || c.relname || '|enabled=' || c.relrowsecurity || ' forced=' || c.relforcerowsecurity
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'core' AND c.relkind = 'r'
UNION ALL
SELECT 'trigger|' || n.nspname || '.' || c.relname || '.' || t.tgname || '|' || pg_get_triggerdef(t.oid)
  FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'core' AND NOT t.tgisinternal
UNION ALL
SELECT 'check|' || n.nspname || '.' || c.relname || '.' || con.conname || '|' || pg_get_constraintdef(con.oid)
  FROM pg_constraint con JOIN pg_class c ON c.oid = con.conrelid JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'core' AND con.contype = 'c'
UNION ALL
SELECT 'exclusion|' || n.nspname || '.' || c.relname || '.' || con.conname || '|' || pg_get_constraintdef(con.oid)
  FROM pg_constraint con JOIN pg_class c ON c.oid = con.conrelid JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'core' AND con.contype = 'x'
UNION ALL
SELECT 'function|' || n.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')|secdef=' || p.prosecdef
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname = 'core'
UNION ALL
SELECT 'grant|' || table_schema || '.' || table_name || '|' || grantee || ':' || string_agg(privilege_type, ',' ORDER BY privilege_type)
  FROM information_schema.role_table_grants WHERE table_schema = 'core' AND grantee NOT IN ('postgres')
  GROUP BY table_schema, table_name, grantee
UNION ALL
SELECT 'role|' || rolname || '|super=' || rolsuper || ' bypassrls=' || rolbypassrls || ' login=' || rolcanlogin
  FROM pg_roles WHERE rolname IN ('app_runtime', 'app_migrator', 'platform_admin')
UNION ALL
SELECT 'sequence-or-index|' || schemaname || '.' || indexname || '|' || indexdef
  FROM pg_indexes WHERE schemaname = 'core' AND indexdef ~ '(WHERE|gist|gin| \(.*\(.*\))';
