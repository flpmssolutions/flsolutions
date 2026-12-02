<#
  Genera el tema 'FL Coral' y las paginas del reporte (Inicio, Resumen, Reservas, Canales) en formato PBIR.
  ATENCION: reemplaza los visuales de esas paginas. Si se editaron a mano en Power BI Desktop, esos cambios se pierden.
  Power BI Desktop tiene que estar cerrado. Uso (desde la raiz del repo):
    powershell -ExecutionPolicy Bypass -File powerbi/tools/build-report.ps1 -ReportDir (Resolve-Path 'powerbi/BI FL.Report').Path
  Guardar este archivo como UTF-8 con BOM (PowerShell 5.1 lee mal los acentos sin BOM).
#>
param([Parameter(Mandatory)] [string] $ReportDir)
$ErrorActionPreference = 'Stop'
$utf8 = New-Object Text.UTF8Encoding($false)
function Save($path, $obj) {
    $dir = Split-Path -Parent $path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    [IO.File]::WriteAllText($path, (ConvertTo-Json -InputObject $obj -Depth 60), $utf8)
}

$coral = '#FF5A5F'; $coralDark = '#E04E53'; $dark = '#333333'; $mid = '#555555'; $lineGray = '#DDDDDD'

# ---------- Tema ----------
$theme = [ordered]@{
    name        = 'FL Coral'
    dataColors  = @('#FF5A5F', '#B4B4B4', '#FF8A8D', '#767676', '#FFC2C3', '#484848', '#FFE3E3', '#D9D9D9')
    background  = '#FFFFFF'
    foreground  = $dark
    tableAccent = $coral
    good = '#3FA34D'; neutral = '#B4B4B4'; bad = $coral
    textClasses = [ordered]@{
        callout = @{ fontSize = 30; fontFace = 'Segoe UI Semibold'; color = $coral }
        title   = @{ fontSize = 12; fontFace = 'Segoe UI Semibold'; color = $dark }
        header  = @{ fontSize = 12; fontFace = 'Segoe UI Semibold'; color = $dark }
        label   = @{ fontSize = 10; fontFace = 'Segoe UI'; color = $mid }
    }
    visualStyles = [ordered]@{
        page = @{ '*' = [ordered]@{
            background = @(@{ color = @{ solid = @{ color = '#F7F7F7' } }; transparency = 0 })
            outspace   = @(@{ color = @{ solid = @{ color = '#FFFFFF' } }; transparency = 0 })
        } }
        '*' = @{ '*' = [ordered]@{
            title      = @(@{ show = $false })
            background = @(@{ show = $false })
            border     = @(@{ show = $false })
            dropShadow = @(@{ show = $false })
        } }
        card = @{ '*' = [ordered]@{
            labels         = @(@{ color = @{ solid = @{ color = $coral } }; fontSize = 28 })
            categoryLabels = @(@{ show = $true; color = @{ solid = @{ color = $mid } }; fontSize = 10 })
        } }
        clusteredBarChart = @{ '*' = [ordered]@{
            legend        = @(@{ show = $false })
            valueAxis     = @(@{ show = $false; gridlineShow = $false })
            categoryAxis  = @(@{ show = $true; fontSize = 9; labelColor = @{ solid = @{ color = $dark } } })
            labels        = @(@{ show = $true; labelPosition = 'InsideEnd'; color = @{ solid = @{ color = '#FFFFFF' } }; fontSize = 8 })
        } }
        clusteredColumnChart = @{ '*' = [ordered]@{
            legend        = @(@{ show = $false })
            valueAxis     = @(@{ show = $false; gridlineShow = $false })
            categoryAxis  = @(@{ show = $true; fontSize = 8; labelColor = @{ solid = @{ color = $dark } } })
            labels        = @(@{ show = $true; color = @{ solid = @{ color = $mid } }; fontSize = 8 })
        } }
        areaChart = @{ '*' = [ordered]@{
            legend        = @(@{ show = $false })
            valueAxis     = @(@{ show = $false; gridlineShow = $false })
            categoryAxis  = @(@{ show = $true; fontSize = 8; labelColor = @{ solid = @{ color = $dark } } })
        } }
        donutChart = @{ '*' = [ordered]@{
            legend        = @(@{ show = $true; position = 'Bottom' })
            labels        = @(@{ show = $true; labelStyle = 'Percent of total'; color = @{ solid = @{ color = $dark } } })
        } }
        slicer = @{ '*' = [ordered]@{
            header = @(@{ show = $false })
        } }
    }
}
Save "$ReportDir\StaticResources\RegisteredResources\FLCoral.json" $theme

# ---------- report.json: registrar el tema ----------
$reportPath = "$ReportDir\definition\report.json"
$report = Get-Content -LiteralPath $reportPath -Raw -Encoding UTF8 | ConvertFrom-Json
$version = $report.themeCollection.baseTheme.reportVersionAtImport
$report.themeCollection | Add-Member -Force -NotePropertyName customTheme -NotePropertyValue ([ordered]@{ name = 'FLCoral.json'; reportVersionAtImport = $version; type = 'RegisteredResources' })
$packages = @($report.resourcePackages | Where-Object { $_.name -ne 'RegisteredResources' })
$packages += [pscustomobject][ordered]@{ name = 'RegisteredResources'; type = 'RegisteredResources'; items = @([ordered]@{ name = 'FLCoral.json'; path = 'FLCoral.json'; type = 'CustomTheme' }) }
$report.resourcePackages = $packages
Save $reportPath $report

# ---------- Ayudas ----------
function L([string] $v) { @{ expr = @{ Literal = @{ Value = $v } } } }
function Color([string] $hex) { @{ solid = @{ color = (L "'$hex'") } } }
function Meas([string] $name) { @{ Measure = @{ Expression = @{ SourceRef = @{ Entity = 'Medidas' } }; Property = $name } } }
function Col([string] $entity, [string] $prop) { @{ Column = @{ Expression = @{ SourceRef = @{ Entity = $entity } }; Property = $prop } } }
function Proj($field, [string] $ref) { [ordered]@{ field = $field; queryRef = $ref; nativeQueryRef = $ref.Split('.', 2)[1] } }
function M([string] $name) { Proj (Meas $name) "Medidas.$name" }
function C([string] $entity, [string] $prop) { Proj (Col $entity $prop) "$entity.$prop" }

$pagesRoot = "$ReportDir\definition\pages"
$script:pageDir = $null; $script:tab = 0; $script:dy = 0
# $dy: espacio extra debajo del encabezado (fila de filtros de moneda). Todo lo que esta en y >= 120 baja $dy.
function New-Page([string] $name, [string] $display, [int] $height, [string] $option = 'FitToWidth', [int] $dy = 0) {
    $script:pageDir = "$pagesRoot\$name"; $script:tab = 0; $script:dy = $dy; $height += $dy
    if (Test-Path -LiteralPath "$script:pageDir\visuals") { Remove-Item -LiteralPath "$script:pageDir\visuals" -Recurse -Force -Confirm:$false }
    Save "$script:pageDir\page.json" ([ordered]@{
        '$schema'     = 'https://developer.microsoft.com/json-schemas/fabric/item/report/definition/page/2.1.0/schema.json'
        name          = $name
        displayName   = $display
        displayOption = $option
        height        = $height
        width         = 1280
    })
}
function Add-Visual([string] $name, [int] $x, [int] $y, [int] $w, [int] $h, [int] $z, $visual) {
    $script:tab++
    if ($y -ge 120) { $y += $script:dy }
    Save "$script:pageDir\visuals\$name\visual.json" ([ordered]@{
        '$schema' = 'https://developer.microsoft.com/json-schemas/fabric/item/report/definition/visualContainer/2.14.0/schema.json'
        name      = $name
        position  = [ordered]@{ x = $x; y = $y; z = $z; height = $h; width = $w; tabOrder = $script:tab }
        visual    = $visual
    })
}
function Run([string] $text, [string] $size = '10pt', [string] $color = '#555555', [bool] $bold = $false) {
    $style = [ordered]@{ fontSize = $size; color = $color }
    if ($bold) { $style.fontWeight = 'bold' }
    [ordered]@{ value = $text; textStyle = $style }
}
function P($runs, [string] $align = $null) { $p = [ordered]@{ textRuns = @($runs) }; if ($align) { $p.horizontalTextAlignment = $align }; $p }
function Textbox($paragraphs, $containerObjects = $null) {
    $v = [ordered]@{ visualType = 'textbox'; objects = @{ general = @(@{ properties = @{ paragraphs = @($paragraphs) } }) } }
    if ($containerObjects) { $v.visualContainerObjects = $containerObjects }
    $v.drillFilterOtherVisuals = $true
    $v
}
function Chart([string] $type, $roles, $sort = $null, $objects = $null) {
    $state = [ordered]@{}
    foreach ($k in $roles.Keys) { $state[$k] = @{ projections = @($roles[$k]) } }
    $query = [ordered]@{ queryState = $state }
    if ($sort) { $query.sortDefinition = $sort }
    $v = [ordered]@{ visualType = $type; query = $query }
    if ($objects) { $v.objects = $objects }
    $v.drillFilterOtherVisuals = $true
    $v
}
function SortBy($field, [string] $dir = 'Ascending') { [ordered]@{ sort = @([ordered]@{ field = $field; direction = $dir }); isDefaultSort = $false } }
function Box([string] $fill, [string] $line, [string] $radius) {
    [ordered]@{
        background = @(@{ properties = [ordered]@{ show = (L 'true'); color = (Color $fill); transparency = (L '0D') } })
        border     = @(@{ properties = [ordered]@{ show = (L 'true'); color = (Color $line); radius = (L "${radius}D"); width = (L '1D') } })
    }
}
$cardBox = Box '#FFFFFF' $lineGray '10'
$badgeBox = Box $coral $coral '4'

# Boton de navegacion a otra pagina.
function NavButton([string] $text, [string] $target, [string] $fill, [string] $hover, [string] $fontColor, [string] $size, [string] $align = 'left') {
    $def = @{ id = 'default' }; $hov = @{ id = 'hover' }
    [ordered]@{
        visualType = 'actionButton'
        objects    = [ordered]@{
            icon    = @(@{ properties = @{ shapeType = (L "'blank'") }; selector = $def })
            text    = @(
                @{ properties = [ordered]@{ show = (L 'true'); text = (L "'$text'"); fontColor = (Color $fontColor); fontSize = (L "${size}D"); bold = (L 'true'); horizontalAlignment = (L "'$align'"); leftMargin = (L '20D') }; selector = $def }
            )
            fill    = @(
                @{ properties = [ordered]@{ show = (L 'true'); fillColor = (Color $fill); transparency = (L '0D') }; selector = $def },
                @{ properties = [ordered]@{ show = (L 'true'); fillColor = (Color $hover); transparency = (L '0D') }; selector = $hov }
            )
            outline = @(@{ properties = @{ show = (L 'false') }; selector = $def })
            shape   = @(@{ properties = @{ roundEdge = (L '10L') } })
        }
        visualContainerObjects = [ordered]@{
            visualLink = @(@{ properties = [ordered]@{ show = (L 'true'); type = (L "'PageNavigation'"); navigationSection = (L "'$target'") } })
        }
        drillFilterOtherVisuals = $true
    }
}

# Boton transparente que solo navega (el texto y el dibujo los pone un cuadro de texto debajo, porque el
# texto propio del boton no se muestra de forma confiable). Al pasar el mouse tine de coral suave.
function ClickArea([string] $target, [string] $hoverTransparency = '80D') {
    $def = @{ id = 'default' }; $hov = @{ id = 'hover' }
    [ordered]@{
        visualType = 'actionButton'
        objects    = [ordered]@{
            icon    = @(@{ properties = @{ shapeType = (L "'blank'") }; selector = $def })
            text    = @(@{ properties = @{ show = (L 'false') } })
            fill    = @(
                @{ properties = @{ show = (L 'true') } },
                @{ properties = [ordered]@{ fillColor = (Color '#FFFFFF'); transparency = (L '100D') }; selector = $def },
                @{ properties = [ordered]@{ fillColor = (Color $coral); transparency = (L $hoverTransparency) }; selector = $hov }
            )
            outline = @(@{ properties = @{ show = (L 'false') } })
        }
        visualContainerObjects = [ordered]@{
            visualLink = @(@{ properties = [ordered]@{ show = (L 'true'); type = (L "'PageNavigation'"); navigationSection = (L "'$target'") } })
        }
        drillFilterOtherVisuals = $true
    }
}

# Boton dibujado: cuadro de texto con fondo, borde y texto + area clickeable transparente encima.
function Add-Button([string] $name, [int] $x, [int] $y, [int] $w, [int] $h, [int] $z, [string] $text, [string] $target, [string] $size, [string] $spacer) {
    Add-Visual "${name}Fondo" $x $y $w $h $z (Textbox @(
        (P @(Run ' ' $spacer)),
        (P @(Run $text $size $dark $true) 'center')
    ) (Box '#FFFFFF' $lineGray '8'))
    Add-Visual $name $x $y $w $h ($z + 500) (ClickArea $target)
}

function Header([string] $title, $cards, [int] $slicerX) {
    $x = 40; $z = 1000
    foreach ($c in $cards) {
        Add-Visual "kpi$z" $x 20 $c[1] 90 $z (Chart 'card' @{ Values = (M $c[0]) })
        $x += $c[1] + 10; $z++
    }
    # Filtro de periodo (fecha desde / hasta), sincronizado entre todas las paginas.
    $slicer = Chart 'slicer' @{ Values = (C 'Calendario' 'Fecha') } $null @{
        data = @(@{ properties = @{ mode = (L "'Between'") } })
    }
    $slicer.syncGroup = [ordered]@{ groupName = 'Periodo'; fieldChanges = $true; filterChanges = $true }
    Add-Visual 'filtroPeriodo' $slicerX 30 260 70 1090 $slicer
    Add-Visual 'titulo' ($slicerX + 270) 30 (1240 - $slicerX - 270) 60 1091 (Textbox @(P @(Run $title '22pt' $dark $true) 'right'))

    # Fila de moneda: Moneda 1 / Moneda 2 del cliente y fecha de la cotizacion (dolar oficial de cada noche o de hoy).
    # Seleccion unica: Power BI siempre deja un valor elegido (el primero: Moneda 1 y "de cada noche").
    Add-Visual 'filtroMoneda' 40 112 170 60 1092 (DropdownSlicer (C 'bi report_currency' 'Moneda') 'Moneda')
    Add-Visual 'filtroCotizacion' 220 112 250 60 1093 (DropdownSlicer (C 'Cotización' 'Cotización') 'Cotizacion')
    Add-Visual 'monedaTexto' 480 118 500 50 1094 (Chart 'card' @{ Values = (M 'Moneda y cotización') } $null @{
        labels         = @(@{ properties = [ordered]@{ fontSize = (L '11D'); color = (Color $mid) } })
        categoryLabels = @(@{ properties = @{ show = (L 'false') } })
    })
}
function DropdownSlicer($projection, [string] $syncGroup) {
    $s = Chart 'slicer' @{ Values = $projection } $null ([ordered]@{
        data      = @(@{ properties = @{ mode = (L "'Dropdown'") } })
        selection = @(@{ properties = @{ singleSelect = (L 'true') } })
        header    = @(@{ properties = [ordered]@{ show = (L 'true'); fontColor = (Color $mid); textSize = (L '9D') } })
    })
    $s.syncGroup = [ordered]@{ groupName = $syncGroup; fieldChanges = $true; filterChanges = $true }
    $s
}
function Section([int] $n, [int] $top, [string] $title, $paragraphs) {
    Add-Visual "seccion$n"      40 $top         1200 420 (10 * $n) (Textbox @(P @(Run ' ')) $cardBox)
    Add-Visual "seccion${n}num" 60 ($top + 20)  32   32  (1100 + $n) (Textbox @(P @(Run "$n" '14pt' '#FFFFFF' $true) 'center') $badgeBox)
    Add-Visual "seccion${n}tit" 100 ($top + 18) 900  40  (1110 + $n) (Textbox @(P @(Run $title '14pt' $dark $true)))
    Add-Visual "seccion${n}txt" 60 ($top + 90)  300  300 (1120 + $n) (Textbox $paragraphs)
}
function Footer([int] $y) {
    Add-Button 'volverInicio' 40 $y 130 36 1500 '‹  Inicio' 'inicio' '11pt' '2pt'
    Add-Visual 'pie' 960 $y 280 30 1501 (Textbox @(P @(Run 'FL Solutions' '10pt' $dark $true) 'right'))
}
function B([string] $t) { Run $t '10pt' $dark $true }

# Paginas (nombres internos estables).
$pInicio = 'inicio'; $pResumen = 'dce111984004004edbd2'; $pReservas = 'reservas'; $pCanales = 'canales'

# =====================================================================================
# INICIO: logo + indice
# =====================================================================================
# Logo centrado arriba; debajo, un rectangulo largo por pagina con su nombre (blanco con acento coral a
# la izquierda; al pasar el mouse se pinta de coral).
New-Page $pInicio 'Inicio' 720 'FitToPage'
Add-Visual 'logo'   580 48 120 120 1000 (Textbox @(P @(Run 'FL' '46pt' '#FFFFFF' $true) 'center') (Box $coral $coral '24'))
Add-Visual 'marca'  340 180 600 56 1001 (Textbox @(P @(Run 'FL Solutions' '30pt' $dark $true) 'center'))
Add-Visual 'bajada' 340 236 600 34 1002 (Textbox @(P @(Run 'Analítica para alojamientos' '13pt' $mid) 'center'))
Add-Visual 'linea'  610 282 60 4 1003 (Textbox @(P @(Run ' ' '1pt')) (Box $coral $coral '2'))

$items = @(@('Resumen', $pResumen), @('Reservas', $pReservas), @('Canales', $pCanales))
$y = 318; $i = 0
foreach ($it in $items) {
    $i++
    Add-Button "boton$i" 336 $y 614 76 (2100 + $i) $it[0] $it[1] '20pt' '9pt'
    Add-Visual "acento$i" 330 $y 10 76 (2300 + $i) (Textbox @(P @(Run ' ' '1pt')) (Box $coral $coral '4'))
    $y += 96
}
Add-Visual 'ayuda' 340 ($y + 6) 600 30 2200 (Textbox @(P @(Run 'Elegí una sección para empezar' '10pt' '#999999') 'center'))

# =====================================================================================
# RESUMEN
# =====================================================================================
New-Page $pResumen 'Resumen' 1490 'FitToWidth' 60
Header 'Resumen de tu alojamiento' @(@('Ocupación %', 170), @('ADR', 170), @('Ingreso alojamiento', 200)) 620

Section 1 130 'Ocupación y temporada' @(
    (P @((Run 'La ocupación es '), (B 'noches ocupadas ÷ noches disponibles'), (Run '. Las unidades fuera de servicio no cuentan como disponibles.'))),
    (P @(Run ' ')),
    (P @((B 'Las barras '), (Run 'muestran qué meses del año rinden más; '), (B 'la curva '), (Run 'muestra cómo evolucionó mes a mes, incluidas las reservas ya confirmadas para los próximos meses.')))
)
Add-Visual 'ocupacionPorMes' 380 200 300 330 1200 (Chart 'clusteredBarChart' ([ordered]@{ Category = (C 'Calendario' 'Mes'); Y = (M 'Ocupación %') }) (SortBy (Col 'Calendario' 'Mes')))
Add-Visual 'ocupacionEvolucion' 700 200 520 330 1201 (Chart 'areaChart' ([ordered]@{ Category = (C 'Calendario' 'Año-Mes'); Y = (M 'Ocupación %') }) (SortBy (Col 'Calendario' 'Año-Mes')))

Section 2 570 'Ingresos por alojamiento' @(
    (P @((B 'Ingreso por alojamiento '), (Run 'según la fecha de cada noche, en la moneda elegida arriba. Por defecto cada noche se convierte con el dólar oficial de ese día; con "Oficial de hoy", todo el período se convierte al valor actual.'))),
    (P @(Run ' ')),
    (P @((Run 'Arriba está el '), (B 'ADR'), (Run ' (tarifa promedio por noche ocupada). Las cancelaciones y los no-show no suman ingreso por alojamiento.')))
)
Add-Visual 'ingresoPorMes' 380 640 840 330 1300 (Chart 'clusteredColumnChart' ([ordered]@{ Category = (C 'Calendario' 'Año-Mes'); Y = (M 'Ingreso alojamiento') }) (SortBy (Col 'Calendario' 'Año-Mes')))

Section 3 1010 'Canales de venta' @(
    (P @((Run 'Qué parte de tus '), (B 'noches vendidas'), (Run ' aportó cada canal, y cuánto ingreso dejó cada uno.'))),
    (P @(Run ' ')),
    (P @((Run 'Más detalle en la página '), (B 'Canales'), (Run '.')))
)
Add-Visual 'nochesPorCanal' 380 1080 360 330 1400 (Chart 'donutChart' ([ordered]@{ Category = (C 'bi kpi_channel_daily' 'Canal'); Y = (M 'Noches vendidas (canal)') }))
Add-Visual 'ingresoPorCanal' 760 1080 460 330 1401 (Chart 'clusteredBarChart' ([ordered]@{ Category = (C 'bi kpi_channel_daily' 'Canal'); Y = (M 'Ingreso alojamiento (canal)') }) (SortBy (Meas 'Ingreso alojamiento (canal)') 'Descending'))
Footer 1446

# =====================================================================================
# RESERVAS
# =====================================================================================
New-Page $pReservas 'Reservas' 1490 'FitToWidth' 60
Header 'Reservas' @(@('Reservas (estadías)', 160), @('Noches por reserva', 160), @('Precio promedio por reserva', 200), @('Cancelaciones %', 160)) 780

Section 1 130 'Duración y precio por reserva' @(
    (P @((Run 'Cuántas noches dura una reserva típica y '), (B 'cuánto deja cada reserva'), (Run ' en promedio (ingreso por alojamiento, sin canceladas ni no-show).'))),
    (P @(Run ' ')),
    (P @((Run 'Las reservas se cuentan en el '), (B 'mes de su check-in'), (Run '.')))
)
Add-Visual 'reservasPorDuracion' 380 200 380 330 1200 (Chart 'clusteredColumnChart' ([ordered]@{ Category = (C 'bi reservation_monthly' 'Duración'); Y = (M 'Reservas (estadías)') }) (SortBy (Col 'bi reservation_monthly' 'Duración')))
Add-Visual 'precioPorMes' 780 200 440 330 1201 (Chart 'clusteredColumnChart' ([ordered]@{ Category = (C 'Calendario' 'Año-Mes'); Y = (M 'Precio promedio por reserva') }) (SortBy (Col 'Calendario' 'Año-Mes')))

Section 2 570 'Origen de los huéspedes' @(
    (P @((B 'Nacionalidad'), (Run ' y '), (B 'rango de edad'), (Run ' de los huéspedes, cuando la fuente los informa.'))),
    (P @(Run ' ')),
    (P @((Run 'Elegí el período arriba (por ejemplo, enero a abril). Para proteger la privacidad, en cada mes los países con menos de 5 reservas se juntan en '), (B '"Otros"'), (Run '. Con años completos (1/1 al 31/12) se ve el detalle anual, que es más completo.')))
)
Add-Visual 'reservasPorPais' 380 640 440 330 1300 (Chart 'clusteredBarChart' ([ordered]@{ Category = (C 'bi guest_mix' 'Categoría'); Y = (M 'Reservas por país') }) (SortBy (Meas 'Reservas por país') 'Descending'))
Add-Visual 'reservasPorEdad' 840 640 380 330 1301 (Chart 'clusteredBarChart' ([ordered]@{ Category = (C 'bi guest_mix' 'Categoría'); Y = (M 'Reservas por edad') }) (SortBy (Col 'bi guest_mix' 'Categoría')))

Section 3 1010 'Anticipación y cancelaciones' @(
    (P @((Run 'Con cuánta '), (B 'anticipación'), (Run ' reservan tus huéspedes (días entre la reserva y el check-in).'))),
    (P @(Run ' ')),
    (P @((Run 'A la derecha, el '), (B '% de reservas canceladas'), (Run ' según el mes de check-in.')))
)
Add-Visual 'reservasPorAnticipacion' 380 1080 380 330 1400 (Chart 'clusteredColumnChart' ([ordered]@{ Category = (C 'bi reservation_monthly' 'Anticipación'); Y = (M 'Reservas (estadías)') }) (SortBy (Col 'bi reservation_monthly' 'Anticipación')))
Add-Visual 'cancelacionesPorMes' 780 1080 440 330 1401 (Chart 'clusteredColumnChart' ([ordered]@{ Category = (C 'Calendario' 'Año-Mes'); Y = (M 'Cancelaciones %') }) (SortBy (Col 'Calendario' 'Año-Mes')))
Footer 1446

# =====================================================================================
# CANALES
# =====================================================================================
New-Page $pCanales 'Canales' 1050 'FitToWidth' 60
Header 'Canales' @(@('Noches vendidas (canal)', 160), @('ADR por canal', 160), @('Comisión % (canal)', 160), @('Ingreso neto (canal)', 190)) 760

Section 1 130 'Participación de cada canal' @(
    (P @((Run 'Qué parte de las '), (B 'noches vendidas'), (Run ' aportó cada canal, y cómo cambió mes a mes.'))),
    (P @(Run ' ')),
    (P @(Run 'Depender mucho de un solo canal es un riesgo: si cambia sus reglas, cambia tu ocupación.'))
)
Add-Visual 'participacionCanal' 380 200 340 330 1200 (Chart 'donutChart' ([ordered]@{ Category = (C 'bi kpi_channel_daily' 'Canal'); Y = (M 'Noches vendidas (canal)') }))
Add-Visual 'nochesCanalPorMes' 740 200 480 330 1201 (Chart 'clusteredColumnChart' ([ordered]@{
    Category = (C 'Calendario' 'Año-Mes'); Series = (C 'bi kpi_channel_daily' 'Canal'); Y = (M 'Noches vendidas (canal)')
}) (SortBy (Col 'Calendario' 'Año-Mes')) @{
    legend = @(@{ properties = [ordered]@{ show = (L 'true'); position = (L "'Top'") } })
    labels = @(@{ properties = @{ show = (L 'false') } })
})

Section 2 570 'Tarifa y comisiones por canal' @(
    (P @((B 'ADR por canal'), (Run ': cuánto cobrás en promedio por noche en cada canal.'))),
    (P @(Run ' ')),
    (P @((B 'Comisión %'), (Run ' e '), (B 'ingreso neto'), (Run ': lo que te queda después de pagarle al canal.')))
)
Add-Visual 'adrPorCanal' 380 640 270 330 1300 (Chart 'clusteredBarChart' ([ordered]@{ Category = (C 'bi kpi_channel_daily' 'Canal'); Y = (M 'ADR por canal') }) (SortBy (Meas 'ADR por canal') 'Descending'))
Add-Visual 'comisionPorCanal' 665 640 270 330 1301 (Chart 'clusteredBarChart' ([ordered]@{ Category = (C 'bi kpi_channel_daily' 'Canal'); Y = (M 'Comisión % (canal)') }) (SortBy (Meas 'Comisión % (canal)') 'Descending'))
Add-Visual 'netoPorCanal' 950 640 270 330 1302 (Chart 'clusteredBarChart' ([ordered]@{ Category = (C 'bi kpi_channel_daily' 'Canal'); Y = (M 'Ingreso neto (canal)') }) (SortBy (Meas 'Ingreso neto (canal)') 'Descending'))
Footer 1006

# ---------- Orden de paginas ----------
Save "$pagesRoot\pages.json" ([ordered]@{
    '$schema'      = 'https://developer.microsoft.com/json-schemas/fabric/item/report/definition/pagesMetadata/1.1.0/schema.json'
    pageOrder      = @($pInicio, $pResumen, $pReservas, $pCanales)
    activePageName = $pInicio
})
"Paginas generadas: Inicio, Resumen, Reservas, Canales"
