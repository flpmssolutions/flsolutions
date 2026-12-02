CREATE VIEW [bi].[kpi_monthly]
AS
SELECT
    k.[tenant_id], k.[property_id], k.[kpi_month], k.[report_currency], k.[fx_rate_type_code],
    k.[nights_available], k.[nights_occupied], k.[nights_owner_block], k.[nights_maintenance_block], k.[nights_out_of_service],
    k.[lodging_revenue], k.[discount_amount], k.[tax_amount], k.[commission_amount], k.[has_estimated_amounts],
    k.[reservations_created], k.[reservations_cancelled], k.[completed_stays], k.[completed_stay_nights],
    k.[lead_time_days_sum], k.[lead_time_reservations], k.[calc_version], k.[calculated_at_utc]
FROM [analytics].[kpi_monthly] AS k;
GO
