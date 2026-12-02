/*
  Spec: bi-reservation-views. Reservas cargadas por el proceso real (como app_job, fecha fija 2026-03-15)
  y leidas desde las vistas bi.
*/
EXEC tSQLt.NewTestClass 'test_bi_views';
GO

CREATE PROCEDURE [test_bi_views].[test reservation_monthly da precio y duracion promedio de las estadias]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'P-1', N'TEST Unidad A', 'confirmed', '2026-04-02', '2026-04-04', @lodging = 200, @commission = 6;
    EXEC [test_util].[add_staging_row] @a, @up, 2, N'P-2', N'TEST Unidad A', 'confirmed', '2026-04-10', '2026-04-14', @lodging = 600, @commission = 18;
    EXEC [test_util].[add_staging_row] @a, @up, 3, N'P-3', N'TEST Unidad A', 'cancelled', '2026-04-20', '2026-04-23', @lodging = 300;
    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    DECLARE @stays INT, @nights INT, @lodging DECIMAL(19, 4), @commission DECIMAL(19, 4), @cancelled INT, @cancel_nights INT, @cancel_lodging DECIMAL(19, 4), @channel NVARCHAR(100);
    SELECT @stays = SUM(reservations), @nights = SUM(nights), @lodging = SUM(lodging_revenue), @commission = SUM(commission_amount), @channel = MAX(channel_name)
    FROM bi.reservation_monthly WHERE tenant_id = @a AND check_in_month = '2026-04-01' AND stay_outcome = 'stay';
    SELECT @cancelled = SUM(reservations), @cancel_nights = SUM(nights), @cancel_lodging = SUM(lodging_revenue)
    FROM bi.reservation_monthly WHERE tenant_id = @a AND check_in_month = '2026-04-01' AND stay_outcome = 'cancelled';

    EXEC tSQLt.AssertEquals 2, @stays;
    EXEC tSQLt.AssertEquals 6, @nights;
    EXEC tSQLt.AssertEquals 800.0000, @lodging;
    EXEC tSQLt.AssertEquals 24.0000, @commission;
    EXEC tSQLt.AssertEquals N'Airbnb', @channel;
    EXEC tSQLt.AssertEquals 1, @cancelled;
    EXEC tSQLt.AssertEquals 0, @cancel_nights;
    EXEC tSQLt.AssertEquals 0.0000, @cancel_lodging;
END;
GO

CREATE PROCEDURE [test_bi_views].[test reservation_monthly clasifica duracion y anticipacion en bandas]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'P-1', N'TEST Unidad A', 'confirmed', '2026-05-11', '2026-05-16', @lodging = 500, @booked_at = '2026-04-01T09:00:00';
    EXEC [test_util].[add_staging_row] @a, @up, 2, N'P-2', N'TEST Unidad A', 'confirmed', '2026-05-20', '2026-05-22', @lodging = 200;
    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    SELECT stay_length_band, stay_length_order, lead_time_band, lead_time_order
    INTO #actual FROM bi.reservation_monthly WHERE tenant_id = @a AND check_in_month = '2026-05-01';
    SELECT TOP (0) * INTO #expected FROM #actual;
    INSERT INTO #expected VALUES (N'5-7 noches', 3, N'31-60 días', 3), (N'1-2 noches', 1, N'Sin dato', 6);
    EXEC tSQLt.AssertEqualsTable '#expected', '#actual';
END;
GO

CREATE PROCEDURE [test_bi_views].[test los KPIs por canal incluyen el nombre del canal]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'P-1', N'TEST Unidad A', 'confirmed', '2026-04-02', '2026-04-04', @lodging = 200, @source_system_code = 'booking';
    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    DECLARE @daily NVARCHAR(100) = (SELECT MAX(channel_name) FROM bi.kpi_channel_daily WHERE tenant_id = @a AND source_system_code = 'booking');
    DECLARE @monthly NVARCHAR(100) = (SELECT MAX(channel_name) FROM bi.kpi_channel_monthly WHERE tenant_id = @a AND source_system_code = 'booking');
    EXEC tSQLt.AssertEquals N'Booking.com', @daily;
    EXEC tSQLt.AssertEquals N'Booking.com', @monthly;
END;
GO
