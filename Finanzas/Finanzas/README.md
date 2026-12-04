# Finanzas — finanzas personales para iPhone

Aplicación nativa para iPhone (SwiftUI + SwiftData) para administrar efectivo, tarjetas y cuentas,
ingresos pendientes, suscripciones, gastos recurrentes, compras a meses y estadísticas.
Funciona sin conexión, guarda todo en el iPhone y usa pesos mexicanos (MXN).

La regla central: **el saldo total y el disponible real nunca se confunden.**

| Pantalla | Fórmula |
|---|---|
| Inicio — **Saldo total** | Efectivo + Tarjetas y cuentas + Ingresos pendientes |
| Disponible real | Efectivo + Tarjetas y cuentas − Compromisos pendientes (− deuda de crédito, si así se configura) |

Los ingresos pendientes **nunca** forman parte del disponible real.

---

## 1. Requisitos

- Mac con **Xcode 16 o posterior** (el proyecto usa carpetas sincronizadas, formato de Xcode 16).
- iPhone con **iOS 17 o posterior** (SwiftData requiere iOS 17).
- Una cuenta de Apple (gratuita o del Apple Developer Program) para instalar en tu iPhone.
- Sin dependencias externas, servidores ni servicios de pago.

## 2. Instalar y ejecutar

1. Descarga o clona el repositorio:
   ```bash
   git clone https://github.com/TU_USUARIO/Finanzas.git
   cd Finanzas
   open Finanzas.xcodeproj
   ```
2. En Xcode, selecciona el proyecto **Finanzas** → target **Finanzas** → pestaña **Signing & Capabilities**:
   - Marca *Automatically manage signing*.
   - En *Team* elige tu cuenta de Apple (Xcode → Settings → Accounts para agregarla).
   - Cambia el *Bundle Identifier* `com.example.finanzas` por uno propio, por ejemplo `com.tunombre.finanzas`.
3. Conecta tu iPhone por cable (o en la misma red Wi‑Fi), selecciónalo como destino arriba en Xcode y pulsa **Run** (⌘R).
4. La primera vez, en el iPhone: **Configuración → General → VPN y gestión de dispositivos** → confía en tu certificado de desarrollador.
   En iOS 16 o posterior también debes activar **Configuración → Privacidad y seguridad → Modo de desarrollador**.

> Con una cuenta gratuita de Apple, la app instalada caduca a los 7 días: vuelve a ejecutarla desde Xcode para renovarla
> (tus datos se conservan). Con el Apple Developer Program dura un año o puedes distribuirla por TestFlight.

### Si el proyecto no abre en tu versión de Xcode

Se incluye `project.yml` para regenerarlo con [XcodeGen](https://github.com/yonaskolb/XcodeGen):
```bash
brew install xcodegen
xcodegen generate
open Finanzas.xcodeproj
```

## 3. Pruebas unitarias

En Xcode: **Product → Test** (⌘U). Desde la terminal:
```bash
xcodebuild test -project Finanzas.xcodeproj -scheme Finanzas \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```
Las pruebas usan una base de datos en memoria y una fecha fija, por lo que son deterministas. Cubren:

- **El ejemplo obligatorio del documento** (`ValidationExampleTests`): $12,500 / $8,500 → $12,500 / $11,000 → $12,000 / $11,000.
- Ingresos recibidos, ingresos pendientes, recepción total y parcial, cancelación, retraso, préstamos.
- Gastos, transferencias, ajustes, edición y eliminación con recálculo de saldos.
- Suscripciones, gastos recurrentes, pagos únicos, pausa/reanudación/cancelación, periodos vencidos.
- Mensualidades, compras con intereses, abonos a capital (reduciendo plazo o importe), liquidación, tarjetas de crédito.
- Prevención de pagos y cobros duplicados (incluido abrir la app varias veces el mismo día).
- Persistencia: cierre y reapertura de la base de datos en disco.
- Respaldo/restauración, CSV, estadísticas y planificación de notificaciones.

## 4. Uso rápido

- **Botón +** (abajo a la derecha en cada pestaña): gasto, ingreso, transferencia, ingreso pendiente, gasto recurrente, suscripción o compra a meses.
- **Inicio**: saldo total y su desglose; toca una cuenta para ver su saldo, agregar dinero, registrar gastos, transferir, ajustar el saldo y consultar su historial. El engrane abre la configuración.
- **Disponible real**: lo que puedes gastar, el desglose de compromisos y los próximos pagos.
- **Movimientos**: historial completo con búsqueda y filtros por fecha, mes, categoría, tipo, efectivo/tarjetas y cuenta. Desliza para eliminar; toca para editar.
- **Pagos**: próximos pagos (y los vencidos por confirmar), gastos recurrentes, suscripciones y compras a meses. El icono de calendario abre el **calendario financiero**.
- **Estadísticas**: gastos e ingresos del periodo, comparación con el periodo anterior, gastos por categoría, evolución mensual, compromisos e ingresos pendientes vs. recibidos.
- **Configuración**: Face ID, notificaciones, modo de mensualidades, categorías, CSV, respaldo, restauración, datos de demostración y borrado total.

Para ver la app con datos: Configuración → **Cargar datos de demostración** (reproduce el ejemplo del documento). Se eliminan con un botón sin tocar tus datos.

## 5. Reglas financieras implementadas

1. Inicio muestra un único **saldo total** con un desglose discreto (efectivo, tarjetas, ingresos pendientes).
2. El disponible real solo aparece en su pestaña y nunca incluye ingresos pendientes.
3. Registrar un ingreso pendiente lo suma de inmediato al saldo total.
4. Recibirlo (total o parcialmente) crea un movimiento de "cobro" hacia la cuenta elegida: el pendiente baja y la cuenta sube en lo mismo, **el saldo total no cambia**.
5. Si pasa la fecha estimada sin recibirse, sigue en el saldo total y se marca **Retrasado** (a partir del día siguiente).
6. Cancelarlo lo retira del saldo total. No se puede recibir más de lo pendiente ni recibir uno ya recibido.
7. Los compromisos (suscripciones, gastos recurrentes, pagos únicos y mensualidades) se descuentan del disponible real desde que se registran, **sin tocar el dinero real** antes de su fecha.
8. Al pagarse, el compromiso se convierte en un gasto real y deja de ser compromiso: el disponible real no cambia.
9. Cada periodo de pago tiene un identificador único y una clave determinista (obligación + fecha, o compra + número de mensualidad). Antes de pagar se verifica que siga pendiente y que no tenga ya un movimiento: **nunca se descuenta dos veces**.
10. Cada obligación periódica tiene **un solo compromiso futuro**: el siguiente periodo se agrega al día siguiente del vencimiento anterior.
11. Las transferencias internas no son ingresos ni gastos; los ajustes de saldo tampoco.
12. Los saldos **no se guardan**: se calculan sumando los movimientos. Editar o eliminar cualquier movimiento recalcula todo; eliminar un pago lo devuelve a pendiente y eliminar un cobro lo devuelve a ingresos pendientes.
13. Todos los importes se manejan en **centavos enteros** (`Int64`): sin errores de redondeo. Los repartos de mensualidades suman exactamente el total (los centavos sobrantes van en la última).

### Tarjetas de crédito

- El **límite de crédito nunca se suma** como dinero propio; solo se usa para avisar si un cargo lo excede.
- Un cargo en la tarjeta aumenta su **deuda**. Por cada tarjeta puedes elegir si su deuda se descuenta del disponible real (activado por defecto).
- Pagar la tarjeta es una **transferencia** desde tu cuenta hacia la tarjeta: reduce la deuda y no cuenta como gasto (el gasto ya se contó al hacer el cargo).
- **Compras a meses en tarjeta de crédito**: la compra no se registra como deuda completa al inicio. Cada mensualidad pendiente es un compromiso; al pagarse se convierte en cargo de la tarjeta (deuda) y deja de ser compromiso. Así la compra y sus mensualidades nunca se restan dos veces.
- En Configuración puedes elegir que el disponible real descuente todas las mensualidades pendientes (predeterminado) o solo la próxima.

## 6. Limitaciones de iOS y soluciones adoptadas

| Limitación | Solución |
|---|---|
| iOS no garantiza ejecutar una app en segundo plano a una hora exacta. | Los vencimientos se revisan **al abrir la app y al volver a primer plano**. Los pagos con "pago automático" se registran con su fecha de vencimiento real (aunque abras la app días después); los demás quedan **por confirmar** y siguen contando como compromiso. Ejecutar la revisión varias veces es seguro. |
| Máximo de 64 notificaciones locales pendientes por app. | Se programan las 60 más próximas y se reprograman cada vez que la app pasa a segundo plano o se abre. |
| Las notificaciones no pueden consultar saldos al momento de mostrarse. | El aviso de saldo insuficiente se calcula con los saldos del momento en que se programa. |
| Face ID requiere que el iPhone tenga código configurado. | Se usa autenticación del dispositivo (Face ID, Touch ID o código). Si el iPhone no tiene código, el bloqueo no se puede activar. |
| Quincenal tiene varias interpretaciones. | Se implementa como dos pagos al mes separados 15 días (por ejemplo 1 y 16, o 15 y 30; en meses cortos se usa el último día). Para "cada 14 días" usa frecuencia personalizada. |

## 7. Arquitectura

```
Finanzas/
├── App/            Punto de entrada, navegación (pestañas, hojas), bloqueo con Face ID
├── Core/           Lógica financiera pura (sin base de datos): importes, fechas,
│                   recurrencias, saldo total / disponible real, mensualidades, estadísticas
├── Models/         Modelos SwiftData: Account, Movement, SpendingCategory, PendingIncome,
│                   Obligation, InstallmentPlan, ScheduledPayment
├── Services/       Operaciones sobre la base de datos:
│   ├── LedgerService          efectivo, cuentas, movimientos, ajustes
│   ├── PendingIncomeService   ingresos pendientes y su recepción
│   ├── ObligationService      gastos recurrentes y suscripciones (generación de periodos)
│   ├── PaymentService         pagos, confirmaciones y revisión de vencimientos
│   ├── InstallmentService     compras a meses, abonos y liquidación
│   ├── NotificationService    notificaciones locales
│   ├── BackupService          respaldo JSON, restauración, CSV, borrado total
│   ├── CategoryService, DemoDataService, BiometricAuth, AppSettings
├── Views/          Pantallas SwiftUI por sección y componentes reutilizables (Theme, Components)
└── Assets.xcassets Icono y color de acento
FinanzasTests/      Pruebas unitarias (XCTest)
```

- Los cálculos de `Core/` trabajan con protocolos (`LedgerAccount`, `LedgerMovement`, …) que los modelos implementan; por eso se prueban sin interfaz.
- Las relaciones entre registros usan identificadores `UUID` explícitos, lo que hace los respaldos y la restauración fiables.
- Ninguna vista contiene lógica financiera: todas las operaciones pasan por los servicios.

## 8. Datos, privacidad y respaldos

- Todo se guarda localmente con SwiftData. No se usan servidores ni iCloud sincronizado.
- No se piden contraseñas bancarias ni números de tarjeta.
- **Respaldo**: Configuración → Crear respaldo genera un archivo `.json` que puedes guardar en Archivos o iCloud Drive.
- **Restaurar**: Configuración → Restaurar respaldo reemplaza toda la información por la del archivo.
- **CSV**: Configuración → Exportar movimientos (compatible con Excel/Numbers; gastos en negativo).
- **Borrar todo**: Configuración → Borrar todos los datos (requiere escribir BORRAR).

## 9. Mantenimiento

- **Agregar una categoría predeterminada**: edita `DefaultCategories` en `Models/SpendingCategory.swift` con un UUID fijo nuevo.
- **Cambiar colores o tipografía**: `Views/Components/Theme.swift`.
- **Agregar un campo a un modelo**: dale siempre un valor predeterminado (`var campo: Tipo = valor`) para que SwiftData migre automáticamente los datos existentes; agrégalo también a `BackupService` (DTO y restauración).
- **Cambiar reglas financieras**: modifica `Core/` o el servicio correspondiente y ejecuta las pruebas (⌘U). `ValidationExampleTests` debe seguir pasando.
- Antes de actualizar la app instalada, crea un respaldo.

## 10. Subir a GitHub

```bash
cd Finanzas
git init
git add .
git commit -m "Finanzas: versión inicial"
git branch -M main
git remote add origin https://github.com/TU_USUARIO/Finanzas.git
git push -u origin main
```
