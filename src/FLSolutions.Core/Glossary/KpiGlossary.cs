namespace FLSolutions.Core.Glossary;

/// <summary>Definición fija de un indicador: qué mide, cómo se calcula y un ejemplo con números.</summary>
public sealed record KpiDefinition(string Id, string Name, string WhatItMeans, string Formula, string Example, string? Note = null);

/// <summary>
/// Glosario de indicadores. Es texto fijo a propósito: una definición tiene que ser exacta y siempre la misma.
/// Las reglas reflejan las de cálculo de la base (<c>calc_version = '1'</c>); si cambia una, cambia la otra.
/// </summary>
public static class KpiGlossary
{
    public static readonly IReadOnlyList<KpiDefinition> Entries =
    [
        new("ocupacion", "Ocupación",
            "Qué parte de las noches que tenías para vender se ocupó.",
            "Noches ocupadas ÷ noches disponibles",
            "3 cabañas durante 30 días son 90 noches disponibles. Si se ocuparon 63, la ocupación es 70 %.",
            "Las noches fuera de servicio y los bloqueos del propietario no cuentan como disponibles. Mantenimiento sí cuenta. Una reserva cancelada o un no-show no ocupan."),
        new("adr", "ADR (tarifa promedio por noche)",
            "Cuánto cobraste, en promedio, por cada noche que vendiste.",
            "Ingresos por alojamiento ÷ noches ocupadas",
            "Si 63 noches ocupadas dejaron $ 6.300.000 de alojamiento, el ADR es $ 100.000.",
            "No incluye impuestos ni descuenta la comisión del canal."),
        new("revpar", "RevPAR (ingreso por noche disponible)",
            "Cuánto ingresó por cada noche que tenías para vender, se haya ocupado o no. Combina precio y ocupación en un solo número.",
            "Ingresos por alojamiento ÷ noches disponibles",
            "Con $ 6.300.000 de alojamiento y 90 noches disponibles, el RevPAR es $ 70.000. Es lo mismo que ADR × ocupación ($ 100.000 × 70 %)."),
        new("ingresos", "Ingresos por alojamiento",
            "Lo que se cobró por las noches de estadía que caen dentro del período.",
            "Suma del alojamiento de cada noche del período",
            "Una reserva de 4 noches por $ 400.000 que empieza el 30 de junio suma $ 100.000 a junio y $ 300.000 a julio.",
            "Se cuenta por noche de estadía, no por fecha de cobro. Las canceladas y los no-show no suman."),
        new("reservas", "Reservas nuevas",
            "Cuántas reservas se hicieron en el período, sin importar para cuándo es la estadía.",
            "Cantidad de reservas con fecha de reserva dentro del período",
            "Una reserva hecha el 10 de marzo para alojarse en julio cuenta en marzo."),
        new("estadia", "Estadía promedio",
            "Cuántas noches se queda, en promedio, cada huésped.",
            "Noches de las estadías completadas ÷ estadías completadas",
            "Si 20 estadías que terminaron en el mes sumaron 70 noches, la estadía promedio es 3,5 noches.",
            "Se cuenta en el mes del check-out."),
        new("anticipacion", "Anticipación",
            "Con cuántos días de adelanto te reservan.",
            "Promedio de días entre la fecha de reserva y el check-in",
            "Una reserva hecha el 1 de mayo para entrar el 21 de mayo tiene 20 días de anticipación.",
            "Solo entran las reservas cuya fuente informa la fecha de reserva."),
        new("cancelacion", "Tasa de cancelación",
            "Qué parte de las reservas terminó cancelada.",
            "Reservas canceladas ÷ reservas nuevas",
            "Si en el mes entraron 40 reservas y se cancelaron 6, la tasa es 15 %.",
            "La cancelación se cuenta en la fecha en que se registró, no en la de la estadía."),
        new("comision", "Comisión del canal",
            "Lo que se queda Airbnb, Booking u otro canal por cada reserva.",
            "Comisión ÷ ingresos por alojamiento",
            "Con $ 1.000.000 de alojamiento y $ 150.000 de comisión, el canal se queda con el 15 % y tu ingreso neto es $ 850.000."),
        new("estimadas", "Noches con montos estimados",
            "Noches cuyo precio no vino en el archivo y tuvimos que calcular.",
            "Total de la reserva ÷ cantidad de noches",
            "Una reserva de 3 noches por $ 100.000 queda en $ 33.333,33, $ 33.333,33 y $ 33.333,34.",
            "El total del mes es exacto. Lo aproximado es el reparto día por día, y por eso el ADR de un día puntual puede no coincidir con tu tarifa."),
    ];
}
