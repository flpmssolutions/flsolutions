/*
  Spec: tenant-isolation, "Datos sinteticos de dos tenants en dev" (escenario "Datos listos para el tablero").
  Verifica los datos que deja Seed.DevData.sql. Si los tenants sinteticos no existen (por ejemplo,
  en una base de CI sin seed), el test termina sin verificar nada.
*/
EXEC tSQLt.NewTestClass 'test_dev_seed';
GO

CREATE PROCEDURE [test_dev_seed].[test cada tenant sintetico tiene KPIs de 12 meses atras a 3 adelante y una carga con observaciones]
AS
BEGIN
    IF NOT EXISTS (SELECT 1 FROM ops.tenant WHERE name IN (N'Tenant A — Cabañas del Lago', N'Tenant B — Lofts Palermo'))
        RETURN;

    DECLARE @this_month DATE = DATEFROMPARTS(YEAR(GETDATE()), MONTH(GETDATE()), 1);
    DECLARE @first DATE = DATEADD(MONTH, -12, @this_month), @last DATE = DATEADD(MONTH, 3, @this_month);

    -- Meses del rango sin fila mensual con disponibilidad, por tenant sintetico.
    ;WITH [months] AS
    (
        SELECT @first AS [m]
        UNION ALL SELECT DATEADD(MONTH, 1, [m]) FROM [months] WHERE [m] < @last
    )
    SELECT t.name, m.m
    INTO #missing
    FROM ops.tenant AS t
    CROSS JOIN [months] AS m
    WHERE t.name IN (N'Tenant A — Cabañas del Lago', N'Tenant B — Lofts Palermo')
      AND NOT EXISTS (SELECT 1 FROM bi.kpi_monthly AS k WHERE k.tenant_id = t.tenant_id AND k.kpi_month = m.m AND k.nights_available > 0);

    DECLARE @missing INT = (SELECT COUNT(*) FROM #missing);
    DECLARE @daily_tenants INT = (
        SELECT COUNT(DISTINCT k.tenant_id) FROM bi.kpi_daily AS k
        INNER JOIN ops.tenant AS t ON t.tenant_id = k.tenant_id
        WHERE t.name IN (N'Tenant A — Cabañas del Lago', N'Tenant B — Lofts Palermo') AND k.kpi_date BETWEEN @first AND EOMONTH(@last));
    DECLARE @warning_uploads INT = (
        SELECT COUNT(DISTINCT b.tenant_id) FROM ops.upload_batch AS b
        INNER JOIN ops.tenant AS t ON t.tenant_id = b.tenant_id
        WHERE t.name IN (N'Tenant A — Cabañas del Lago', N'Tenant B — Lofts Palermo') AND b.status_code = 'completed_with_warnings');

    EXEC tSQLt.AssertEquals 0, @missing, N'Faltan meses de KPIs para algun tenant sintetico';
    EXEC tSQLt.AssertEquals 2, @daily_tenants;
    EXEC tSQLt.AssertEquals 2, @warning_uploads;
END;
GO
