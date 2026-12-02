/*
  Spec: reservation-lifecycle.
  El proceso de estados se ejecuta como app_job con el tenant fijado (como en produccion)
  y con @as_of_utc fijo. Las propiedades usan 'Argentina Standard Time' (UTC-3).
*/
EXEC tSQLt.NewTestClass 'test_reservation_status';
GO

CREATE PROCEDURE [test_reservation_status].[SetUp]
AS
BEGIN
    EXEC [test_util].[create_role_users];
END;
GO

/* Ejecuta el proceso de estados para un tenant como app_job. */
CREATE PROCEDURE [test_reservation_status].[refresh]
    @tenant_id INT,
    @as_of_utc DATETIME2(3),
    @changed INT = NULL OUTPUT
AS
BEGIN
    DECLARE @err NVARCHAR(4000);
    DECLARE @sql NVARCHAR(400) = CONCAT(N'EXEC analytics.usp_reservation_refresh_effective_status @as_of_utc = ''',
                                        CONVERT(VARCHAR(23), @as_of_utc, 126), N''', @reservations_changed = @result OUTPUT;');
    EXEC [test_util].[set_context] @tenant_id = @tenant_id;
    EXEC [test_util].[run_as] 'test_job', @sql, @changed OUTPUT, NULL, @err OUTPUT;
    EXEC [test_util].[set_context];
    IF @err IS NOT NULL EXEC tSQLt.Fail @err;
END;
GO

CREATE PROCEDURE [test_reservation_status].[test confirmada pasa a in_house el dia del check-in]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @r INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    -- Ejemplo del usuario: check-in lunes 9/3, check-out miercoles 11/3; corre el lunes al mediodia.
    EXEC [test_util].[add_reservation] @a, @pa, @ua, @upa, N'R-1', '2026-03-09', '2026-03-11', 'confirmed', @r OUTPUT;

    EXEC [test_reservation_status].[refresh] @a, '2026-03-09T15:00:00';

    DECLARE @status VARCHAR(30), @origin VARCHAR(10), @source VARCHAR(30);
    SELECT @status = effective_status_code, @origin = effective_status_origin, @source = source_status_code
    FROM analytics.reservation WHERE reservation_id = @r;
    EXEC tSQLt.AssertEquals 'in_house', @status;
    EXEC tSQLt.AssertEquals 'system', @origin;
    EXEC tSQLt.AssertEquals 'confirmed', @source, N'El estado de la fuente no se modifica';
END;
GO

CREATE PROCEDURE [test_reservation_status].[test in_house pasa a completada el dia del check-out sin archivo nuevo]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @r INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    -- Archivo del lunes: reserva in_house con check-out el miercoles 11/3. El miercoles no llega archivo.
    EXEC [test_util].[add_reservation] @a, @pa, @ua, @upa, N'R-1', '2026-03-08', '2026-03-11', 'in_house', @r OUTPUT;

    EXEC [test_reservation_status].[refresh] @a, '2026-03-10T15:00:00';  -- martes: sigue alojada
    DECLARE @tuesday VARCHAR(30) = (SELECT effective_status_code FROM analytics.reservation WHERE reservation_id = @r);
    EXEC [test_reservation_status].[refresh] @a, '2026-03-11T15:00:00';  -- miercoles: completada
    DECLARE @wednesday VARCHAR(30) = (SELECT effective_status_code FROM analytics.reservation WHERE reservation_id = @r);

    EXEC tSQLt.AssertEquals 'in_house', @tuesday;
    EXEC tSQLt.AssertEquals 'completed', @wednesday;
END;
GO

CREATE PROCEDURE [test_reservation_status].[test confirmada con check-out pasado pasa directo a completada]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @r INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[add_reservation] @a, @pa, @ua, @upa, N'R-1', '2026-03-01', '2026-03-04', 'confirmed', @r OUTPUT;

    EXEC [test_reservation_status].[refresh] @a, '2026-03-10T15:00:00';

    DECLARE @status VARCHAR(30) = (SELECT effective_status_code FROM analytics.reservation WHERE reservation_id = @r);
    EXEC tSQLt.AssertEquals 'completed', @status;
    DECLARE @hist INT = (SELECT COUNT(*) FROM analytics.reservation_status_history
                         WHERE reservation_id = @r AND from_status_code = 'confirmed' AND to_status_code = 'completed');
    EXEC tSQLt.AssertEquals 1, @hist, N'Un solo salto confirmed -> completed en el historial';
END;
GO

CREATE PROCEDURE [test_reservation_status].[test confirmada futura no cambia]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @r INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[add_reservation] @a, @pa, @ua, @upa, N'R-1', '2026-03-20', '2026-03-22', 'confirmed', @r OUTPUT;

    EXEC [test_reservation_status].[refresh] @a, '2026-03-10T15:00:00';

    DECLARE @status VARCHAR(30) = (SELECT effective_status_code FROM analytics.reservation WHERE reservation_id = @r);
    EXEC tSQLt.AssertEquals 'confirmed', @status;
END;
GO

CREATE PROCEDURE [test_reservation_status].[test los estados terminales no se tocan]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    DECLARE @cancelled INT, @no_show INT, @completed INT, @changed INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[add_reservation] @a, @pa, @ua, @upa, N'R-C', '2026-03-01', '2026-03-03', 'cancelled', @cancelled OUTPUT;
    EXEC [test_util].[add_reservation] @a, @pa, @ua, @upa, N'R-N', '2026-03-09', '2026-03-12', 'no_show', @no_show OUTPUT;
    EXEC [test_util].[add_reservation] @a, @pa, @ua, @upa, N'R-K', '2026-03-04', '2026-03-06', 'completed', @completed OUTPUT;

    EXEC [test_reservation_status].[refresh] @a, '2026-03-10T15:00:00', @changed OUTPUT;

    DECLARE @s1 VARCHAR(30) = (SELECT effective_status_code FROM analytics.reservation WHERE reservation_id = @cancelled);
    DECLARE @s2 VARCHAR(30) = (SELECT effective_status_code FROM analytics.reservation WHERE reservation_id = @no_show);
    DECLARE @s3 VARCHAR(30) = (SELECT effective_status_code FROM analytics.reservation WHERE reservation_id = @completed);
    EXEC tSQLt.AssertEquals 'cancelled', @s1;
    EXEC tSQLt.AssertEquals 'no_show', @s2;
    EXEC tSQLt.AssertEquals 'completed', @s3;
    EXEC tSQLt.AssertEquals 0, @changed;
END;
GO

CREATE PROCEDURE [test_reservation_status].[test usa el dia local de la propiedad y no el dia UTC]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @r INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[add_reservation] @a, @pa, @ua, @upa, N'R-1', '2026-03-11', '2026-03-13', 'confirmed', @r OUTPUT;

    -- 11/3 02:00 UTC = 10/3 23:00 en Argentina: todavia no es el dia del check-in.
    EXEC [test_reservation_status].[refresh] @a, '2026-03-11T02:00:00';
    DECLARE @before VARCHAR(30) = (SELECT effective_status_code FROM analytics.reservation WHERE reservation_id = @r);
    -- 11/3 03:30 UTC = 11/3 00:30 en Argentina: ya es el dia del check-in.
    EXEC [test_reservation_status].[refresh] @a, '2026-03-11T03:30:00';
    DECLARE @after VARCHAR(30) = (SELECT effective_status_code FROM analytics.reservation WHERE reservation_id = @r);

    EXEC tSQLt.AssertEquals 'confirmed', @before;
    EXEC tSQLt.AssertEquals 'in_house', @after;
END;
GO

CREATE PROCEDURE [test_reservation_status].[test correr dos veces seguidas no cambia nada la segunda vez]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @r1 INT, @r2 INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[add_reservation] @a, @pa, @ua, @upa, N'R-1', '2026-03-09', '2026-03-12', 'confirmed', @r1 OUTPUT;
    EXEC [test_util].[add_reservation] @a, @pa, @ua, @upa, N'R-2', '2026-03-01', '2026-03-03', 'in_house', @r2 OUTPUT;
    DECLARE @first INT, @second INT, @hist_after_first INT, @hist_after_second INT;

    EXEC [test_reservation_status].[refresh] @a, '2026-03-10T15:00:00', @first OUTPUT;
    SET @hist_after_first = (SELECT COUNT(*) FROM analytics.reservation_status_history WHERE tenant_id = @a);
    EXEC [test_reservation_status].[refresh] @a, '2026-03-10T15:00:00', @second OUTPUT;
    SET @hist_after_second = (SELECT COUNT(*) FROM analytics.reservation_status_history WHERE tenant_id = @a);

    EXEC tSQLt.AssertEquals 2, @first;
    EXEC tSQLt.AssertEquals 0, @second;
    EXEC tSQLt.AssertEquals @hist_after_first, @hist_after_second;
END;
GO

CREATE PROCEDURE [test_reservation_status].[test el cambio automatico queda en el historial con origen sistema y sin carga]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @r INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[add_reservation] @a, @pa, @ua, @upa, N'R-1', '2026-03-05', '2026-03-08', 'in_house', @r OUTPUT;

    EXEC [test_reservation_status].[refresh] @a, '2026-03-10T15:00:00';

    SELECT from_status_code, to_status_code, origin, upload_id, recorded_at_utc
    INTO #actual
    FROM analytics.reservation_status_history WHERE reservation_id = @r;

    SELECT TOP (0) * INTO #expected FROM #actual;
    INSERT INTO #expected VALUES ('in_house', 'completed', 'system', NULL, '2026-03-10T15:00:00');
    EXEC tSQLt.AssertEqualsTable '#expected', '#actual';
END;
GO

CREATE PROCEDURE [test_reservation_status].[test misma reserva de origen en el mismo tenant es rechazada]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @r INT, @errno INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[add_reservation] @a, @pa, @ua, @upa, N'HM123', '2026-03-01', '2026-03-03', 'confirmed', @r OUTPUT;

    BEGIN TRY
        EXEC [test_util].[add_reservation] @a, @pa, @ua, @upa, N'HM123', '2026-04-01', '2026-04-03', 'confirmed', @r OUTPUT;
    END TRY
    BEGIN CATCH
        SET @errno = ERROR_NUMBER();
    END CATCH;

    EXEC tSQLt.AssertEquals 2627, @errno, N'Violacion de unicidad (tenant, sistema de origen, ID de origen)';
END;
GO

CREATE PROCEDURE [test_reservation_status].[test el mismo ID de origen en otro tenant se acepta]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @r1 INT, @r2 INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[add_reservation] @a, @pa, @ua, @upa, N'HM123', '2026-03-01', '2026-03-03', 'confirmed', @r1 OUTPUT;
    EXEC [test_util].[add_reservation] @b, @pb, @ub, @upb, N'HM123', '2026-03-01', '2026-03-03', 'confirmed', @r2 OUTPUT;

    IF @r1 IS NULL OR @r2 IS NULL OR @r1 = @r2 EXEC tSQLt.Fail N'Ambas reservas debieron crearse';
END;
GO

CREATE PROCEDURE [test_reservation_status].[test un estado fuera del catalogo es rechazado]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @errno INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;

    BEGIN TRY
        UPDATE analytics.reservation SET source_status_code = 'pending_payment' WHERE reservation_id = @ra;
    END TRY
    BEGIN CATCH
        SET @errno = ERROR_NUMBER();
    END CATCH;

    EXEC tSQLt.AssertEquals 547, @errno;
END;
GO

CREATE PROCEDURE [test_reservation_status].[test fechas invertidas son rechazadas]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @r INT, @errno INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;

    BEGIN TRY
        EXEC [test_util].[add_reservation] @a, @pa, @ua, @upa, N'R-X', '2026-03-05', '2026-03-05', 'confirmed', @r OUTPUT;
    END TRY
    BEGIN CATCH
        SET @errno = ERROR_NUMBER();
    END CATCH;

    EXEC tSQLt.AssertEquals 547, @errno, N'CHECK check_out > check_in';
END;
GO

CREATE PROCEDURE [test_reservation_status].[test el catalogo tiene exactamente los cinco estados]
AS
BEGIN
    SELECT status_code INTO #actual FROM analytics.reservation_status;
    SELECT TOP (0) * INTO #expected FROM #actual;
    INSERT INTO #expected VALUES ('confirmed'), ('in_house'), ('completed'), ('cancelled'), ('no_show');
    EXEC tSQLt.AssertEqualsTable '#expected', '#actual';
END;
GO
