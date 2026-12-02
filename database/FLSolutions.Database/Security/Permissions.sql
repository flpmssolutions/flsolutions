/* ---------- app_portal ---------- */
GRANT SELECT, INSERT, UPDATE ON SCHEMA::[ops] TO [app_portal];
GO
GRANT SELECT, INSERT, UPDATE ON SCHEMA::[staging] TO [app_portal];
GO
GRANT SELECT ON SCHEMA::[analytics] TO [app_portal];
GO
GRANT EXECUTE ON SCHEMA::[ops] TO [app_portal];
GO
GRANT EXECUTE ON SCHEMA::[analytics] TO [app_portal];
GO

/* ---------- app_job ---------- */
GRANT SELECT, INSERT, UPDATE, DELETE ON SCHEMA::[analytics] TO [app_job];
GO
GRANT SELECT, INSERT, UPDATE, DELETE ON SCHEMA::[staging] TO [app_job];
GO
GRANT SELECT ON SCHEMA::[ops] TO [app_job];
GO
GRANT EXECUTE ON SCHEMA::[ops] TO [app_job];
GO
GRANT EXECUTE ON SCHEMA::[analytics] TO [app_job];
GO

/* ---------- powerbi_reader: solo el esquema bi ---------- */
GRANT SELECT ON SCHEMA::[bi] TO [powerbi_reader];
GO
DENY SELECT ON SCHEMA::[ops] TO [powerbi_reader];
GO
DENY SELECT ON SCHEMA::[analytics] TO [powerbi_reader];
GO
DENY SELECT ON SCHEMA::[staging] TO [powerbi_reader];
GO

/* ---------- platform_admin ---------- */
GRANT SELECT ON SCHEMA::[ops] TO [platform_admin];
GO
