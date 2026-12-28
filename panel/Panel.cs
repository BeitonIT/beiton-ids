// Panel de Beiton IDS. Se abre a mano, como administrador, y solo en el propio equipo: no escucha en ningún puerto.
// Lee con Lector.cs. Todo lo que cambia algo lo hacen las funciones de nucleo.ps1, que lleva dentro.
// Con «icono» como argumento es solo el icono junto al reloj (Icono.cs). Con «soltar», sin ventana, quita el bloqueo que nadie confirmó: lo llama una tarea de Windows.
using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Management.Automation;
using System.Management.Automation.Runspaces;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;

static class Programa
{
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr ventana);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr ventana, int como);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr ventana);

    [STAThread]
    static int Main(string[] args)
    {
        if (args.Length == 1 && args[0] == "icono") return Icono.Correr();
        if (args.Length == 1 && args[0] == "soltar") return Soltar();
        bool primero;
        using (new Mutex(true, "BeitonIDS-panel" + (args.Length > 0 ? Guid.NewGuid().ToString() : ""), out primero))
        {
            if (!primero) { TraerAlFrente(); return 0; }
            var app = Diseno.Iniciar();
            using (var motor = new Motor())
            {
                var panel = new Panel(motor, args);
                app.Run(panel);
                return panel.Falla ? 1 : 0;
            }
        }
    }

    static int Soltar()
    {
        using (var motor = new Motor())
            try { motor.Correr("Invoke-Soltar", null).GetAwaiter().GetResult(); return 0; }
            catch (Exception) { return 1; }     // la tarea lo intenta otra vez en 5 minutos
    }

    static void TraerAlFrente()
    {
        using (var yo = Process.GetCurrentProcess())
            foreach (var p in Process.GetProcessesByName(yo.ProcessName))
                using (p)
                {
                    // El icono es el mismo programa, pero no tiene ventana.
                    if (p.Id == yo.Id || p.SessionId != yo.SessionId || p.MainWindowHandle == IntPtr.Zero) continue;
                    if (IsIconic(p.MainWindowHandle)) ShowWindow(p.MainWindowHandle, 9);
                    SetForegroundWindow(p.MainWindowHandle);
                }
    }
}

// Corre las funciones de nucleo.ps1 dentro del programa, una a la vez y siempre con tope.
sealed class Motor : IDisposable
{
    readonly SemaphoreSlim turno = new SemaphoreSlim(1);
    Runspace espacio;

    static string Script(string nombre)
    {
        using (var r = new StreamReader(Assembly.GetExecutingAssembly().GetManifestResourceStream(nombre))) return r.ReadToEnd();
    }

    void Abrir()
    {
        if (espacio != null) return;
        var estado = InitialSessionState.CreateDefault();
        estado.ExecutionPolicy = Microsoft.PowerShell.ExecutionPolicy.Bypass;
        var nuevo = RunspaceFactory.CreateRunspace(estado);
        nuevo.Open();
        foreach (var nombre in Assembly.GetExecutingAssembly().GetManifestResourceNames().Where(n => n.EndsWith(".ps1")).OrderBy(n => n))
            using (var ps = PowerShell.Create()) { ps.Runspace = nuevo; ps.AddScript("$ErrorActionPreference = 'Stop'").Invoke(); ps.Commands.Clear(); ps.AddScript(Script(nombre)).Invoke(); }
        espacio = nuevo;
    }

    public async Task<PSObject> Correr(string funcion, Dictionary<string, object> datos, int tope = 3)
    {
        await turno.WaitAsync();
        try
        {
            return await Task.Run(() =>
            {
                Abrir();
                using (var ps = PowerShell.Create())
                {
                    ps.Runspace = espacio;
                    ps.AddCommand(funcion);
                    if (datos != null) foreach (var d in datos) ps.AddParameter(d.Key, d.Value);
                    var espera = ps.BeginInvoke();
                    if (!espera.AsyncWaitHandle.WaitOne(TimeSpan.FromMinutes(tope)))
                    {
                        ps.BeginStop(null, null);
                        espacio = null;   // el siguiente intento empieza limpio
                        throw new TimeoutException("No terminó en " + tope + " minutos.");
                    }
                    return ps.EndInvoke(espera).LastOrDefault();
                }
            });
        }
        finally { turno.Release(); }
    }

    public void Dispose() { if (espacio != null) espacio.Dispose(); }
}

// Un renglón de cualquiera de las tablas.
public sealed class Renglon
{
    public DateTime Fecha { get; set; }
    public DateTime? Hasta { get; set; }
    public string Que { get; set; }
    public string Direccion { get; set; }
    public string Servicio { get; set; }
    public string Usuario { get; set; }
    public long Intentos { get; set; }
    public bool Nuevo { get; set; }
    public string Tono { get { return Que == null ? "" : Que == "Bloqueo" ? "mal" : Que == "Intento fallido" ? "ojo" : Que.StartsWith("Desbloqueo") ? "bien" : ""; } }
}

// Un número con sus botones de más y menos.
sealed class Numero
{
    readonly TextBox caja;
    readonly int minimo, maximo;
    public event Action Cambio;

    public Numero(TextBox caja, Button menos, Button mas, int minimo, int maximo)
    {
        this.caja = caja; this.minimo = minimo; this.maximo = maximo;
        menos.Click += delegate { Valor = Valor - 1; };
        mas.Click += delegate { Valor = Valor + 1; };
        caja.PreviewTextInput += delegate(object s, TextCompositionEventArgs e) { e.Handled = !e.Text.All(c => c >= '0' && c <= '9'); };
        caja.PreviewKeyDown += delegate(object s, KeyEventArgs e)
        {
            if (e.Key == Key.Up) { Valor = Valor + 1; e.Handled = true; }
            if (e.Key == Key.Down) { Valor = Valor - 1; e.Handled = true; }
        };
        caja.LostKeyboardFocus += delegate { Valor = Valor; };
        caja.TextChanged += delegate { if (Cambio != null) Cambio(); };
    }

    public int Valor
    {
        get { int n; return int.TryParse(caja.Text, out n) ? Math.Max(minimo, Math.Min(maximo, n)) : minimo; }
        set { string t = Math.Max(minimo, Math.Min(maximo, value)).ToString(); if (caja.Text != t) caja.Text = t; }
    }
}

// Un servicio con su casilla y sus intentos. 0 = los generales.
sealed class FilaServicio
{
    public readonly string Clave;
    readonly CheckBox vigila, propios;
    readonly Numero intentos;
    readonly TextBlock general;
    public readonly Grid Vista = new Grid { Margin = new Thickness(0, 7, 0, 7) };
    int numeroGeneral = 5;
    readonly Action verGeneral;
    public event Action Cambio;

    public void General(int n) { numeroGeneral = n; verGeneral(); }

    public FilaServicio(string clave, string nombre, bool si, int veces, FrameworkElement estilos)
    {
        Clave = clave;
        Func<string, Style> estilo = n => (Style)estilos.FindResource(n);
        vigila = new CheckBox { Style = estilo("Casilla"), Content = nombre, IsChecked = si, VerticalAlignment = VerticalAlignment.Center };
        propios = new CheckBox { Style = estilo("Casilla"), Content = "Otro número", IsChecked = veces > 0, VerticalAlignment = VerticalAlignment.Center, Width = 128 };
        var caja = new TextBox { Width = 52, Margin = new Thickness(8, 0, 8, 0), TextAlignment = TextAlignment.Center, Padding = new Thickness(2, 0, 2, 0), MaxLength = 2, Text = (veces > 0 ? veces : 5).ToString() };
        Button menos = new Button { Style = estilo("Paso"), Content = "−" }, mas = new Button { Style = estilo("Paso"), Content = "+" };
        System.Windows.Automation.AutomationProperties.SetName(propios, "Otro número de intentos para " + nombre);
        System.Windows.Automation.AutomationProperties.SetName(caja, "Intentos de " + nombre);
        System.Windows.Automation.AutomationProperties.SetName(menos, "Menos intentos de " + nombre);
        System.Windows.Automation.AutomationProperties.SetName(mas, "Más intentos de " + nombre);
        intentos = new Numero(caja, menos, mas, 3, 50);
        var pasos = new StackPanel { Orientation = Orientation.Horizontal, Width = 148 };
        general = new TextBlock { Style = estilo("Nota"), VerticalAlignment = VerticalAlignment.Center };
        pasos.Children.Add(menos); pasos.Children.Add(caja); pasos.Children.Add(mas);
        Vista.ColumnDefinitions.Add(new ColumnDefinition());
        Vista.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        Vista.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(148) });
        Grid.SetColumn(propios, 1); Grid.SetColumn(pasos, 2); Grid.SetColumn(general, 2);
        Vista.Children.Add(vigila); Vista.Children.Add(propios); Vista.Children.Add(pasos); Vista.Children.Add(general);
        Action ver = delegate
        {
            propios.IsEnabled = vigila.IsChecked == true;
            pasos.Visibility = vigila.IsChecked == true && propios.IsChecked == true ? Visibility.Visible : Visibility.Hidden;
            general.Text = vigila.IsChecked != true ? "No se vigila" : propios.IsChecked == true ? "" : numeroGeneral + ", como en Ajustes";
        };
        verGeneral = ver;
        propios.Click += delegate { if (propios.IsChecked == true) intentos.Valor = numeroGeneral; };
        RoutedEventHandler toca = delegate { ver(); if (Cambio != null) Cambio(); };
        vigila.Checked += toca; vigila.Unchecked += toca; propios.Checked += toca; propios.Unchecked += toca;
        intentos.Cambio += delegate { if (Cambio != null) Cambio(); };
        ver();
    }

    public string Texto { get { return Clave + "|" + (vigila.IsChecked == true) + "|" + (vigila.IsChecked == true && propios.IsChecked == true ? intentos.Valor : 0); } }
#if PRUEBA
    public void Poner(bool si, int veces) { vigila.IsChecked = si; propios.IsChecked = veces > 0; if (veces > 0) intentos.Valor = veces; }
#endif
}

sealed class Panel : Window
{
    const string Correo = "contacto@beiton.mx", Sitio = "https://beiton.mx", Soporte = "https://soporte.beiton.mx";

    readonly Motor motor;
    readonly string[] args;
    readonly FrameworkElement raiz;
    readonly DispatcherTimer reloj = new DispatcherTimer { Interval = TimeSpan.FromSeconds(15) };
    readonly Dictionary<string, FrameworkElement> paginas = new Dictionary<string, FrameworkElement>();
    readonly DataGrid bloqueos, avisos, registro;
    readonly TextBox buscar, redes, miDireccion;
    readonly RadioButton observar, bloquear, otraVez, primerFallo;
    readonly CheckBox fuerte, siempre, avisaVersion;
    readonly Numero intentos, horas, minutos, horasFuerte;
    readonly Button soltar, vistos, encender, emergencia, guardarRedes, guardarAjustes, actualizar, guardarServicios, revisarConsejos, copiarIdea, escribirIdea, buscarVersion;
    readonly TextBox idea;
    readonly List<FilaServicio> servicios = new List<FilaServicio>();

    List<Suceso> sucesos = new List<Suceso>();
    DateTime visto = DateTime.MinValue, ultimoAviso = DateTime.MinValue;
    DateTime? porConfirmar;
    string motorCarpeta, baseDatos, version = "", disponible = "", mejoras = "", firmaVersion = "";
    bool observando = true, corriendo, ocupado, cambiandoCampos, redesTocadas, ajustesTocados, serviciosTocados, cerrarSinPreguntar, conFalla;
    TaskCompletionSource<bool> respuesta;
    IInputElement antesDePreguntar;
    public bool Falla = false;

    T El<T>(string nombre) where T : class { return (T)raiz.FindName(nombre); }
    TextBlock Texto(string nombre) { return El<TextBlock>(nombre); }

    public Panel(Motor motor, string[] args)
    {
        this.motor = motor;
        this.args = args;
        Title = "Beiton IDS";
        Width = 1120; Height = 720; MinWidth = 960; MinHeight = 560;
        raiz = Diseno.Cargar(this, "Panel.xaml");

        foreach (var nombre in new[] { "Inicio", "Bloqueos", "Avisos", "Registro", "Redes", "Servicios", "Ajustes", "Sugerencias" })
        {
            string cual = nombre;
            paginas[cual] = El<FrameworkElement>("pagina" + cual);
            El<RadioButton>("ir" + cual).Checked += delegate { foreach (var p in paginas) p.Value.Ver(p.Key == cual); if (!ocupado && !conFalla) Decir("", "Verde"); };
        }
        bloqueos = El<DataGrid>("bloqueos"); avisos = El<DataGrid>("avisos"); registro = El<DataGrid>("registro");
        buscar = El<TextBox>("buscar"); redes = El<TextBox>("redes"); miDireccion = El<TextBox>("miDireccion");
        observar = El<RadioButton>("observar"); bloquear = El<RadioButton>("bloquear");
        soltar = El<Button>("soltar"); vistos = El<Button>("vistos"); encender = El<Button>("encender"); emergencia = El<Button>("emergencia");
        guardarRedes = El<Button>("guardarRedes"); guardarAjustes = El<Button>("guardarAjustes"); actualizar = El<Button>("actualizar");
        intentos = new Numero(El<TextBox>("intentos"), El<Button>("intentosMenos"), El<Button>("intentosMas"), 3, 50);
        horas = new Numero(El<TextBox>("horas"), El<Button>("horasMenos"), El<Button>("horasMas"), 0, 720);
        minutos = new Numero(El<TextBox>("minutos"), El<Button>("minutosMenos"), El<Button>("minutosMas"), 0, 59);
        horasFuerte = new Numero(El<TextBox>("horasFuerte"), El<Button>("horasFuerteMenos"), El<Button>("horasFuerteMas"), 1, 8760);
        fuerte = El<CheckBox>("fuerte"); siempre = El<CheckBox>("siempre"); avisaVersion = El<CheckBox>("avisaVersion"); buscarVersion = El<Button>("buscarVersion"); otraVez = El<RadioButton>("otraVez"); primerFallo = El<RadioButton>("primerFallo");
        guardarServicios = El<Button>("guardarServicios"); revisarConsejos = El<Button>("revisarConsejos");
        copiarIdea = El<Button>("copiarIdea"); escribirIdea = El<Button>("escribirIdea"); idea = El<TextBox>("idea");

        Conectar();
#if PRUEBA
        if (args.Length > 0) Diseno.Esconder(this);
#endif
        Loaded += async delegate
        {
            await Hacer("Leyendo…", null, null, null);
            reloj.Start();
#if PRUEBA
            if (args.Length > 0) await Automatico();
#endif
        };
        Closing += async delegate(object s, System.ComponentModel.CancelEventArgs e)
        {
            if (cerrarSinPreguntar) return;
            if (ocupado) { Decir("Espera a que termine.", "Ambar"); e.Cancel = true; return; }
            if (!redesTocadas && !ajustesTocados && !serviciosTocados) return;
            e.Cancel = true;
            if (respuesta == null && await Confirmar("Hay cambios sin guardar", "Si cierras ahora, se pierden.", "Cerrar sin guardar")) { cerrarSinPreguntar = true; Close(); }
        };
        Closed += delegate { reloj.Stop(); };
    }

    void Conectar()
    {
        reloj.Tick += async delegate
        {
            if (ocupado) return;
            // Ya se cumplió el plazo: se vuelve a leer hasta ver que se quitó solo.
            if (porConfirmar != null && DateTime.Now > porConfirmar.Value.AddSeconds(20) && !conFalla) await Hacer("", null, null, null);
            // Hay una versión nueva, o ya toca recordarla: se muestra aunque el panel lleve días abierto.
            else if (motorCarpeta != null && !conFalla && FirmaVersion() != firmaVersion) await Hacer("", null, null, null);
            else await LeerDatos();
        };
        actualizar.Click += async delegate { await Hacer("Leyendo…", null, null, null); };
        encender.Click += async delegate { await Hacer("Encendiendo…", "Resume-Observacion", null, "El servicio está observando: no bloquea a nadie."); };
        emergencia.Click += async delegate
        {
            if (await Confirmar("¿Quitar todos los bloqueos?", "Se sueltan todas las direcciones y el servicio queda apagado, también después de reiniciar, hasta que lo vuelvas a encender.", "Quitar todos"))
                await Hacer("Quitando los bloqueos…", "Clear-Bloqueos", null, "Listo: no queda ningún bloqueo y el servicio está apagado.");
        };
        bloqueos.SelectionChanged += delegate { ActivarSoltar(); };
        soltar.Click += async delegate
        {
            var elegidas = bloqueos.SelectedItems.Cast<Renglon>().Select(r => r.Direccion).ToArray();
            if (elegidas.Length == 0) return;
            string cuales = elegidas.Length == 1 ? elegidas[0] : elegidas.Length + " direcciones";
            if (await Confirmar("¿Desbloquear " + cuales + "?", "Si vuelve a fallar se bloquea otra vez. Para que nunca se bloquee, agrégala en Redes seguras.", "Desbloquear"))
                await Hacer("Desbloqueando… puede tardar medio minuto.", "Unblock-Direcciones", new Dictionary<string, object> { { "Direcciones", elegidas } }, "Desbloqueado: " + cuales + ".");
        };
        El<Button>("confirmar").Click += async delegate { await Hacer("Confirmando…", "Confirm-Bloqueo", null, "Confirmado: el bloqueo se queda activo."); };
        vistos.Click += async delegate { await Hacer("Guardando…", "Set-AvisosVistos", new Dictionary<string, object> { { "Hasta", ultimoAviso } }, "Avisos vistos."); };
        buscar.TextChanged += delegate { Texto("pistaBuscar").Ver(buscar.Text.Length == 0); PintarRegistro(); };
        redes.TextChanged += delegate { if (!cambiandoCampos) redesTocadas = true; };
        guardarRedes.Click += async delegate { await Guardar(!observando, "Redes seguras guardadas."); };
        Action toca = delegate { if (!cambiandoCampos) ajustesTocados = true; };
        observar.Checked += delegate { toca(); };
        bloquear.Checked += delegate { toca(); };
        RoutedEventHandler tocaFuerte = delegate { VerFuerte(); toca(); };
        fuerte.Checked += tocaFuerte; fuerte.Unchecked += tocaFuerte; siempre.Checked += tocaFuerte; siempre.Unchecked += tocaFuerte;
        otraVez.Checked += tocaFuerte; primerFallo.Checked += tocaFuerte; horasFuerte.Cambio += toca;
        intentos.Cambio += toca; intentos.Cambio += delegate { foreach (var s in servicios) s.General(intentos.Valor); }; horas.Cambio += toca; minutos.Cambio += toca;
        guardarAjustes.Click += async delegate
        {
            bool bloquea = bloquear.IsChecked == true;
            if (bloquea && observando && !await Confirmar("¿Empezar a bloquear?", "Estas redes nunca se bloquean:\n\n" + redes.Text.Trim() + "\n\nRevisa que estén todas las direcciones desde donde se administra este equipo.\n\nDespués tienes 10 minutos para confirmar que puedes entrar. Si nadie confirma, el bloqueo se quita solo.", "Empezar a bloquear")) return;
            await Guardar(bloquea, bloquea ? "Guardado. El bloqueo está activo en unos 15 segundos." : "Guardado. Solo observa: no bloquea a nadie.");
        };
        avisaVersion.Checked += delegate { toca(); }; avisaVersion.Unchecked += delegate { toca(); };
        buscarVersion.Click += async delegate { if (disponible.Length > 0) await Actualizarse(); else if (await Hacer("Buscando en GitHub…", "Find-ActualizacionIDS", null, null)) Decir(disponible.Length > 0 ? "Hay una versión nueva: " + disponible + "." : "Ya tienes la última versión.", "Verde"); };
        El<Button>("instalarVersion").Click += async delegate { await Actualizarse(); };
        El<Button>("ahoraNo").Click += async delegate { await Hacer("Guardando…", "Suspend-AvisoVersion", null, "Se te recordará en una semana. Si cambias de idea, está en Ajustes."); };
        guardarServicios.Click += async delegate { await Guardar(!observando, "Servicios guardados."); };
        El<RadioButton>("irSugerencias").Checked += async delegate { await LeerConsejos(); };
        revisarConsejos.Click += async delegate { await LeerConsejos(); };
        idea.TextChanged += delegate { copiarIdea.IsEnabled = escribirIdea.IsEnabled = idea.Text.Trim().Length > 0; };
        copiarIdea.Click += delegate { Copiar("Copiado. Pégalo en un correo para " + Correo + "."); };
        escribirIdea.Click += delegate
        {
            // Un enlace de correo muy largo se corta: entonces se copia.
            string enlace = "mailto:" + Correo + "?subject=" + Uri.EscapeDataString("Sugerencia para Beiton IDS") + "&body=" + Uri.EscapeDataString(Mensaje());
            if (enlace.Length > 2000) { Copiar("Es largo para abrirlo solo. Ya está copiado: pégalo en un correo para " + Correo + "."); return; }
            Abrir(enlace, "Se abrió tu correo con el mensaje. Falta que lo envíes tú. Si no se abrió, usa Copiar.");
        };
        El<Button>("pedirSoporte").Click += delegate { Abrir(Soporte, "Se abrió la página de soporte en tu navegador. Si no se abrió, entra a soporte.beiton.mx."); };
        El<System.Windows.Documents.Hyperlink>("sitio").Click += delegate { Abrir(Sitio, ""); };
        El<Button>("preguntaSi").Click += delegate { Contestar(true); };
        El<Button>("preguntaNo").Click += delegate { Contestar(false); };
        PreviewKeyDown += delegate(object s, KeyEventArgs e) { if (e.Key == Key.Escape && respuesta != null) { e.Handled = true; Contestar(false); } };
    }

    void VerFuerte()
    {
        El<StackPanel>("cajaFuerte").Ver(fuerte.IsChecked == true);
        El<StackPanel>("cajaHorasFuerte").Ver(siempre.IsChecked != true);
    }

    // ---------- Actualizar ----------

    // Baja el instalador ya comprobado, lo abre y cierra el panel: Windows no deja cambiar un programa abierto.
    async Task Actualizarse()
    {
        if (redesTocadas || ajustesTocados || serviciosTocados) { Decir("Hay cambios sin guardar. Guárdalos antes de actualizar.", "Ambar"); return; }
        if (!await Confirmar("¿Actualizar a la versión " + disponible + "?", (mejoras.Length > 0 ? mejoras + "\n\n" : "") + "Se baja de GitHub, se cierra el panel y se abre el instalador: ahí presiona Actualizar. Los bloqueos, los ajustes y las redes seguras se quedan como están.", "Bajar")) return;
        PSObject archivo = null;
        ocupado = true;
        El<Grid>("contenido").IsEnabled = false;
        El<ProgressBar>("avance").Visibility = Visibility.Visible;
        Decir("Bajando la versión " + disponible + "… puede tardar unos minutos.", "Suave");
        string falla = null;
        try
        {
            archivo = await motor.Correr("Receive-ActualizacionIDS", null, 20);
            if (archivo == null) falla = "Ya no hay una versión nueva publicada.";
            else
            {
#if PRUEBA
                File.WriteAllText(Path.Combine(args[0], "instalador.txt"), archivo.ToString());
#else
                using (Process.Start(new ProcessStartInfo(archivo.ToString()) { UseShellExecute = false, WorkingDirectory = Path.GetDirectoryName(archivo.ToString()) })) { }
#endif
            }
        }
        catch (Exception e) { falla = e.Message; }
        ocupado = false;
        El<Grid>("contenido").IsEnabled = true;
        El<ProgressBar>("avance").Visibility = Visibility.Hidden;
        if (falla != null) { Decir(falla, "Rojo"); return; }
#if !PRUEBA
        cerrarSinPreguntar = true;
        Close();
#endif
    }

    string FirmaVersion()
    {
        string carpeta = Path.GetDirectoryName(motorCarpeta);
        return string.Join("|", new[] { "actualizacion.json", "aviso-version.txt" }.Select(a => File.GetLastWriteTimeUtc(Path.Combine(carpeta, a)).Ticks));
    }

    void PintarVersion(PSObject e)
    {
        disponible = Dato(e, "Disponible");
        mejoras = string.Join("\n", Dato(e, "Mejoras").Split('\n').Where(m => m.Trim().Length > 0).Select(m => "• " + m.Trim()));
        El<Border>("cajaVersion").Ver(disponible.Length > 0 && Si(e, "MostrarAviso"));
        Texto("tituloVersion").Text = "Hay una actualización disponible: " + disponible;
        Texto("mejorasVersion").Text = mejoras;
        buscarVersion.Content = disponible.Length > 0 ? "Actualizar" : "Buscar ahora";
        DateTime cuando;
        string revisado = DateTime.TryParse(Dato(e, "Revisado"), System.Globalization.CultureInfo.InvariantCulture, System.Globalization.DateTimeStyles.None, out cuando) ? "Última revisión: " + cuando.ToString("dd/MM/yyyy HH:mm") + "." : "Todavía no se ha revisado.";
        string falla = Dato(e, "FallaActualizar");
        Texto("textoVersion").Text = (disponible.Length > 0 ? "Hay una versión nueva: " + disponible + "." : "Tienes la versión " + version + ". " + revisado) + (falla.Length > 0 ? "\nEl último intento falló. " + falla : "");
    }

    // ---------- Sugerencias ----------

    string Mensaje() { return idea.Text.Trim() + "\r\n\r\nBeiton IDS " + version; }

    void Copiar(string bien)
    {
        try { Clipboard.SetDataObject(Mensaje(), true); Decir(bien, "Verde"); }
        catch (ExternalException) { Decir("Otro programa tiene ocupado el portapapeles. Intenta otra vez.", "Ambar"); }
    }

    // Lo abre el escritorio, sin los permisos de administrador del panel.
    void Abrir(string enlace, string bien)
    {
#if PRUEBA
        File.AppendAllText(Path.Combine(args[0], "enlaces.txt"), enlace + "\n");
#else
        try { Icono.Abrir(enlace); }
        catch (Exception e) { Decir("No se pudo abrir: " + e.Message, "Rojo"); return; }
#endif
        Decir(bien, "Verde");
    }

    async Task LeerConsejos()
    {
        if (!revisarConsejos.IsEnabled) return;
        revisarConsejos.IsEnabled = false;
        Texto("resumenConsejos").Text = "Revisando este equipo…";
        try
        {
            var r = await motor.Correr("Get-ConsejosIDS", null);
            var lista = Lista(r, "Consejos");
            int fuera = sucesos.Where(s => s.Que.StartsWith("Intento") && s.Servicio == "RDP" && s.Cuando > DateTime.Now.AddDays(-1) && !Privada(s.Direccion)).Select(s => s.Direccion).Distinct().Count();
            if (fuera > 0) lista.Insert(0, "Quita Escritorio remoto de internet\nEn 24 horas probaron entrar desde " + (fuera == 1 ? "1 dirección" : fuera.ToString("N0") + " direcciones") + " de internet. Lo más seguro es cerrar ese puerto en el módem y entrar por una VPN.\n");
            var caja = El<StackPanel>("listaConsejos");
            caja.Children.Clear();
            foreach (var c in lista) caja.Children.Add(Consejo(c.Split('\n')));
            string sinDato = Dato(r, "SinDato");
            Texto("resumenConsejos").Text = (lista.Count == 0 ? "No hay nada que mejorar en lo que se revisa." : lista.Count == 1 ? "Hay 1 cosa que conviene mejorar en este equipo." : "Hay " + lista.Count + " cosas que conviene mejorar en este equipo.") +
                " Solo se revisa; no se cambia nada." + (sinDato.Length > 0 ? " No se pudo revisar: " + sinDato + "." : "");
        }
        catch (Exception e) { Texto("resumenConsejos").Text = "No se pudo revisar: " + e.Message; }
        revisarConsejos.IsEnabled = true;
    }

    static bool Privada(string direccion)
    {
        System.Net.IPAddress ip;
        if (!System.Net.IPAddress.TryParse(direccion, out ip)) return true;
        var b = ip.GetAddressBytes();
        if (b.Length == 16) return ip.IsIPv6LinkLocal || (b[0] & 0xFE) == 0xFC || System.Net.IPAddress.IsLoopback(ip);
        return b[0] == 10 || b[0] == 127 || (b[0] == 192 && b[1] == 168) || (b[0] == 169 && b[1] == 254) || (b[0] == 172 && b[1] >= 16 && b[1] <= 31) || (b[0] == 100 && b[1] >= 64 && b[1] <= 127);
    }

    // Partes: título, texto y la página del panel donde se cambia, si la hay.
    Border Consejo(string[] partes)
    {
        var fila = new DockPanel();
        var icono = new TextBlock { Style = (Style)raiz.FindResource("Icono"), Text = "\uE7BA", FontSize = 20, Foreground = Diseno.Color("Ambar"), Margin = new Thickness(0, 2, 16, 0), VerticalAlignment = VerticalAlignment.Top };
        fila.Children.Add(icono);
        if (partes[2].Length > 0)
        {
            string pagina = partes[2];
            var ir = new Button { Style = (Style)raiz.FindResource("Secundario"), Content = "Ir a " + pagina, Margin = new Thickness(16, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center };
            ir.Click += delegate { El<RadioButton>("ir" + pagina).IsChecked = true; };
            DockPanel.SetDock(ir, Dock.Right);
            fila.Children.Add(ir);
        }
        var textos = new StackPanel();
        textos.Children.Add(new TextBlock { Style = (Style)raiz.FindResource("Subtitulo"), Text = partes[0], TextWrapping = TextWrapping.Wrap });
        textos.Children.Add(new TextBlock { Style = (Style)raiz.FindResource("Nota"), Text = partes[1], Margin = new Thickness(0, 3, 0, 0) });
        fila.Children.Add(textos);
        return new Border { Style = (Style)raiz.FindResource("Caja"), Margin = new Thickness(0, 0, 0, 10), Child = fila };
    }

    void ActivarSoltar() { soltar.IsEnabled = corriendo && bloqueos.SelectedItems.Count > 0; }

    // ---------- Datos ----------

    static string Dato(PSObject o, string nombre) { var p = o.Properties[nombre]; return p == null || p.Value == null ? "" : p.Value.ToString(); }
    static bool Si(PSObject o, string nombre) { return Dato(o, nombre) == "True"; }

    static List<string> Lista(PSObject o, string nombre)
    {
        var lista = new List<string>();
        var crudos = o.Properties[nombre].Value;
        if (crudos is PSObject) crudos = ((PSObject)crudos).BaseObject;
        if (crudos is IEnumerable) foreach (var p in (IEnumerable)crudos) lista.Add(p.ToString());
        return lista;
    }

    async Task LeerEstado()
    {
        var e = await motor.Correr("Get-PanelIDS", null);
        motorCarpeta = Dato(e, "Motor");
        baseDatos = Dato(e, "BaseDatos");
        observando = Si(e, "Observando");
        corriendo = Si(e, "Corriendo");
        visto = Vigia.Fecha(Dato(e, "AvisosVistos"));
        int m = int.Parse(Dato(e, "Minutos")), veces = int.Parse(Dato(e, "Intentos")), hf = int.Parse(Dato(e, "HorasFuerte"));
        version = Dato(e, "VersionIDS");
        firmaVersion = FirmaVersion();

        string color = !corriendo ? "Rojo" : observando ? "Ambar" : "Verde";
        El<Border>("estado").Background = Diseno.Color(color + "Suave");
        El<Border>("estadoCirculo").Background = Diseno.Color(color);
        Texto("estadoIcono").Text = !corriendo ? "\uE7E8" : observando ? "\uE7B3" : "\uE73E";
        Texto("modo").Text = !corriendo ? "Apagado" : observando ? "Observando" : "Bloqueo activo";
        Texto("modo").Foreground = Diseno.Color(color);
        Texto("detalle").Text = !corriendo ? "No vigila ni bloquea a nadie." : observando ? "Anota los intentos fallidos y no bloquea a nadie. Para bloquear, ve a Ajustes." :
            "Bloquea durante " + Duracion(m) + " a quien falle " + veces + " veces" + (hf == 0 ? "." : hf < 0 ? ", y para siempre a quien insista." : ", y " + Duracion(60 * hf) + " a quien insista.");
        Texto("version").Text = "Versión " + version + "\nIPBan " + Dato(e, "Version") + (corriendo ? " · " + Dato(e, "MemoriaMB") + " MB" : "");
        PintarVersion(e);
        if (disponible.Length > 0) Texto("version").Text += "\nHay una nueva: " + disponible;
        encender.Ver(!corriendo);
        DateTime limite;
        porConfirmar = DateTime.TryParse(Dato(e, "PorConfirmar"), System.Globalization.CultureInfo.InvariantCulture, System.Globalization.DateTimeStyles.None, out limite) ? (DateTime?)limite : null;
        El<Border>("cajaConfirmar").Ver(porConfirmar != null);
        if (porConfirmar != null) Texto("textoConfirmar").Text = "Entra a este equipo desde otra ventana, como siempre. Si nadie confirma antes de las " + limite.ToString("HH:mm") + ", el bloqueo se quita solo.";
        if (Si(e, "Soltado") && corriendo && observando) Texto("detalle").Text = "El bloqueo se quitó solo porque nadie confirmó a tiempo. Revisa las redes seguras y actívalo otra vez en Ajustes.";

        var lista = Lista(e, "Problemas");
        Texto("problemas").Text = string.Join("\n", lista);
        El<Border>("cajaProblemas").Ver(lista.Count > 0);

        cambiandoCampos = true;
        try
        {
            if (!redesTocadas) redes.Text = Dato(e, "Redes").Replace("\r\n", "\n").Replace("\n", "\r\n");
            if (!ajustesTocados)
            {
                observar.IsChecked = observando;
                bloquear.IsChecked = !observando;
                horas.Valor = m / 60;
                minutos.Valor = m % 60;
                intentos.Valor = veces;
                fuerte.IsChecked = hf != 0;
                siempre.IsChecked = hf < 0;
                horasFuerte.Valor = hf > 0 ? hf : 24;
                primerFallo.IsChecked = Si(e, "AlPrimerFallo");
                otraVez.IsChecked = !Si(e, "AlPrimerFallo");
                avisaVersion.IsChecked = Si(e, "AvisaVersion");
                VerFuerte();
            }
            if (!serviciosTocados) PintarServicios(Lista(e, "Servicios"));
        }
        finally { cambiandoCampos = false; }
        El<Border>("cajaDireccion").Ver(Dato(e, "Sesion") == "Desconocida");
        ActivarSoltar();
    }

    void PintarServicios(List<string> lista)
    {
        // Si no cambió nada no se vuelve a hacer: así no se pierde el lugar.
        if (string.Join("\n", lista.Select(s => s.Substring(0, s.LastIndexOf('|')))) == string.Join("\n", servicios.Select(s => s.Texto))) return;
        var caja = El<StackPanel>("listaServicios");
        caja.Children.Clear();
        servicios.Clear();
        foreach (var s in lista)
        {
            var p = s.Split('|');
            var fila = new FilaServicio(p[0], p[3], p[1] == "True", int.Parse(p[2]), raiz);
            fila.Cambio += delegate { if (!cambiandoCampos) serviciosTocados = true; };
            fila.General(intentos.Valor);
            servicios.Add(fila);
            caja.Children.Add(fila.Vista);
        }
    }

    static string Duracion(int m)
    {
        string h = m / 60 == 1 ? "1 hora" : m / 60 + " horas", r = m % 60 == 1 ? "1 minuto" : m % 60 + " minutos";
        return m < 60 ? r : m % 60 == 0 ? h : h + " y " + r;
    }

    async Task LeerDatos()
    {
        if (motorCarpeta == null) return;
        try
        {
            string carpeta = motorCarpeta, archivo = baseDatos;
            var bloq = await Task.Run(() => Lector.Bloqueos(archivo));
            sucesos = await Task.Run(() => Lector.Registro(carpeta, 20000));
            // Según los ajustes, IPBan pone en cero la cuenta al bloquear; con cuántos fue queda en el registro.
            foreach (var b in bloq.Where(b => b.Intentos == 0)) { var s = sucesos.FirstOrDefault(x => x.Que == "Bloqueo" && x.Direccion == b.Direccion); if (s != null) b.Intentos = s.Intentos; }
            Llenar(bloqueos, bloq.Select(b => new Renglon { Direccion = b.Direccion, Servicio = b.Servicio, Usuario = b.Usuario, Intentos = b.Intentos, Fecha = b.Desde, Hasta = b.Hasta }));
            Texto("resumenBloqueos").Text = bloq.Count == 0 ? (corriendo && observando ? "Está observando: no bloquea a nadie." : "") : "Marca las que quieras soltar. Con Ctrl marcas varias.";
            El<FrameworkElement>("vacioBloqueos").Ver(bloq.Count == 0);
            var hoy = sucesos.Where(s => s.Cuando > DateTime.Now.AddDays(-1) && s.Que.StartsWith("Intento")).ToList();
            Texto("cifra1").Text = bloq.Count.ToString("N0");
            Texto("cifra2").Text = hoy.Count.ToString("N0") + (sucesos.Count >= 20000 ? "+" : "");
            Texto("cifra3").Text = hoy.Select(s => s.Direccion).Distinct().Count().ToString("N0");
            PintarRegistro();
            PintarAvisos();
        }
        catch (Exception e) { Decir("No se pudo leer lo que anota IPBan: " + e.Message, "Rojo"); }
    }

    // Si no cambió nada no se toca: así no se pierden el lugar, el orden ni lo marcado.
    static void Llenar(DataGrid t, IEnumerable<Renglon> nuevos)
    {
        var lista = nuevos.ToList();
        string firma = string.Join("\n", lista.Select(r => r.Fecha.Ticks + "|" + r.Hasta + "|" + r.Direccion + "|" + r.Que + "|" + r.Usuario + "|" + r.Servicio + "|" + r.Intentos + "|" + r.Nuevo));
        if ((string)t.Tag == firma) return;
        t.Tag = firma;
        var marcadas = new HashSet<string>(t.SelectedItems.Cast<Renglon>().Select(r => r.Direccion));
        var orden = t.Items.SortDescriptions.ToList();
        var flechas = t.Columns.Select(c => c.SortDirection).ToList();
        t.ItemsSource = lista;
        foreach (var o in orden) t.Items.SortDescriptions.Add(o);
        for (int i = 0; i < flechas.Count; i++) t.Columns[i].SortDirection = flechas[i];
        if (t.Name == "bloqueos") foreach (var r in lista.Where(r => marcadas.Contains(r.Direccion))) t.SelectedItems.Add(r);
    }

    static Renglon De(Suceso s, bool nuevo) { return new Renglon { Fecha = s.Cuando, Que = s.Que, Direccion = s.Direccion, Servicio = s.Servicio, Usuario = s.Usuario, Nuevo = nuevo }; }

    void PintarAvisos()
    {
        var lista = sucesos.Where(Vigia.EsAviso).ToList();
        ultimoAviso = lista.Count == 0 ? visto : lista.Max(s => s.Cuando);
        int nuevos = lista.Count(s => s.Cuando > visto);
        Llenar(avisos, lista.Take(1000).Select(s => De(s, s.Cuando > visto)));
        Texto("resumenAvisos").Text = lista.Count == 0 ? "" : nuevos == 0 ? "No hay avisos nuevos." : nuevos == 1 ? "1 aviso nuevo, en negritas." : nuevos + " avisos nuevos, en negritas.";
        El<FrameworkElement>("vacioAvisos").Ver(lista.Count == 0);
        vistos.IsEnabled = nuevos > 0;
        El<Border>("globoMenu").Ver(nuevos > 0);
        Texto("cuentaMenu").Text = nuevos > 999 ? "999+" : nuevos.ToString();
        System.Windows.Automation.AutomationProperties.SetName(El<RadioButton>("irAvisos"), nuevos == 0 ? "Avisos" : "Avisos, " + nuevos + " nuevos");
    }

    void PintarRegistro()
    {
        string b = buscar.Text.Trim();
        var lista = sucesos.Where(s => b.Length == 0 || (s.Direccion + " " + s.Usuario + " " + s.Que + " " + s.Servicio).IndexOf(b, StringComparison.CurrentCultureIgnoreCase) >= 0).Take(1000).Select(s => De(s, false)).ToList();
        Llenar(registro, lista);
        Texto("vacioRegistro").Ver(lista.Count == 0);
    }

    // ---------- Acciones ----------

    async Task Guardar(bool conBloqueo, string bien)
    {
        if (await Hacer("Guardando…", "Set-ConfiguracionIDS", new Dictionary<string, object> {
            { "TextoRedes", redes.Text }, { "Bloquear", conBloqueo }, { "MinutosBloqueo", horas.Valor * 60 + minutos.Valor }, { "Intentos", intentos.Valor },
            { "HorasFuerte", fuerte.IsChecked != true ? 0 : siempre.IsChecked == true ? -1 : horasFuerte.Valor }, { "AlPrimerFallo", primerFallo.IsChecked == true },
            { "Servicios", servicios.Select(s => s.Texto).ToArray() }, { "AvisaVersion", avisaVersion.IsChecked == true }, { "MiDireccion", miDireccion.Text.Trim() } }, null))
        {
            redesTocadas = ajustesTocados = serviciosTocados = false;
            await Hacer("Leyendo…", null, null, bien);
        }
    }

    async Task<bool> Hacer(string mientras, string funcion, Dictionary<string, object> datos, string bien)
    {
        if (ocupado) return false;
        ocupado = true;
        El<Grid>("contenido").IsEnabled = false;
        El<ProgressBar>("avance").Visibility = Visibility.Visible;
        Decir(funcion == null ? "" : mientras, "Suave");
        string falla = null;
        try { if (funcion != null) await motor.Correr(funcion, datos); }
        catch (Exception e) { falla = e.Message; }
        // Aunque falle se vuelve a leer: pudo cambiar una parte.
        string alLeer = null;
        try { await LeerEstado(); }
        catch (Exception e) { alLeer = "No se pudo leer el estado: " + e.Message; }
        ocupado = false;
        El<Grid>("contenido").IsEnabled = true;
        El<ProgressBar>("avance").Visibility = Visibility.Hidden;
        falla = falla ?? alLeer;
        Decir(falla ?? bien ?? "", falla != null ? "Rojo" : "Verde");
        await LeerDatos();
        return falla == null;
    }

    void Decir(string texto, string color)
    {
        conFalla = color == "Rojo";     // una falla se queda a la vista aunque se cambie de página
        El<Border>("aviso").Ver(texto.Length > 0);
        El<Border>("aviso").Background = color == "Suave" ? Diseno.Color("Encima") : Diseno.Color(color + "Suave");
        Texto("avisoIcono").Text = color == "Verde" ? "\uE73E" : color == "Suave" ? "\uE895" : "\uE7BA";
        Texto("avisoIcono").Foreground = Texto("avisoTexto").Foreground = Diseno.Color(color);
        Texto("avisoTexto").Text = texto;
    }

    async Task<bool> Confirmar(string titulo, string texto, string si)
    {
        Texto("preguntaTitulo").Text = titulo;
        Texto("preguntaTexto").Text = texto;
        El<Button>("preguntaSi").Content = si;
        antesDePreguntar = Keyboard.FocusedElement;
        El<Grid>("pregunta").Ver(true);
        El<Button>("preguntaNo").Focus();
        respuesta = new TaskCompletionSource<bool>();
        var espera = respuesta.Task;
#if PRUEBA
        if (args.Length > 0) { if (!File.Exists(Path.Combine(args[0], "5-pregunta.png"))) Foto("5-pregunta"); Contestar(true); }
#endif
        return await espera;
    }

    void Contestar(bool si)
    {
        var r = respuesta;
        if (r == null) return;
        respuesta = null;
        El<Grid>("pregunta").Ver(false);
        if (antesDePreguntar != null) antesDePreguntar.Focus();
        r.TrySetResult(si);
    }

#if PRUEBA
    void Foto(string nombre) { UpdateLayout(); SinRecortes(raiz); Diseno.Foto(this, Path.Combine(args[0], nombre + ".png")); }
    void Ir(string pagina) { El<RadioButton>("ir" + pagina).IsChecked = true; UpdateLayout(); }
    // Un cuadro recortado pierde un borde.
    void SinRecortes(DependencyObject o)
    {
        var c = o as Control;
        if (c != null && c.IsVisible && (c is TextBox || c is Button || c is CheckBox) && LayoutInformation.GetLayoutClip(c) != null) Comprobar(false, "recortado: " + c.Name + " " + c.GetType().Name + " " + c.ActualWidth + "x" + c.ActualHeight + " en " + LayoutInformation.GetLayoutClip(c).Bounds);
        for (int i = 0; i < VisualTreeHelper.GetChildrenCount(o); i++) SinRecortes(VisualTreeHelper.GetChild(o, i));
    }
    void Comprobar(bool bien, string que) { if (!bien) { Falla = true; File.AppendAllText(Path.Combine(args[0], "fallas.txt"), que + " [" + Texto("avisoTexto").Text + "]\n"); } }
    List<Renglon> Filas(DataGrid t) { return t.Items.Cast<Renglon>().ToList(); }
    async Task Pulsar(Button b)
    {
        UpdateLayout();
        Comprobar(b.IsEnabled && b.IsVisible, b.Name + " no se puede presionar");
        b.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent));
        for (int i = 0; i < 400; i++) { await Task.Delay(50); if (!ocupado) { await Task.Delay(100); if (!ocupado) return; } }
        Comprobar(false, b.Name + " no terminó");
    }

    async Task Automatico()
    {
        try
        {
            Comprobar(El<Border>("cajaConfirmar").IsVisible && porConfirmar > DateTime.Now.AddMinutes(8) && porConfirmar < DateTime.Now.AddMinutes(11), "por confirmar: " + porConfirmar); Foto("0-confirmar");
            await Pulsar(El<Button>("confirmar")); Comprobar(!El<Border>("cajaConfirmar").IsVisible && !observando, "confirmar");
            Foto("1-inicio");
            Comprobar(Texto("modo").Text == "Bloqueo activo" && Texto("cifra1").Text == "2" && !El<Border>("cajaProblemas").IsVisible, "inicio: " + Texto("modo").Text + " " + Texto("cifra1").Text + " " + Texto("problemas").Text);
            Comprobar(Texto("cifra2").Text == "3" && Texto("cifra3").Text == "2" && Texto("detalle").Text == "Bloquea durante 1 hora a quien falle 5 veces, y 24 horas a quien insista.", "cifras: " + Texto("cifra2").Text + " " + Texto("cifra3").Text + " " + Texto("detalle").Text);

            Ir("Avisos"); Foto("3-avisos");
            Comprobar(Texto("cuentaMenu").Text == "1" && El<Border>("globoMenu").IsVisible && Filas(avisos).Count == 1 && Filas(avisos)[0].Nuevo, "avisos: " + Texto("cuentaMenu").Text);
            await Pulsar(vistos);
            Comprobar(!El<Border>("globoMenu").IsVisible && !vistos.IsEnabled && Filas(avisos).Count == 1 && !Filas(avisos)[0].Nuevo, "avisos vistos");
            File.AppendAllText(Path.Combine(motorCarpeta, "logfile.txt"), DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + ".0001|WARN|IPBan|Banning ip address: 9.9.9.9, user name: x, config blacklisted: False, count: 5, extra info: , duration: 01:00:00\n");
            await LeerDatos();
            Comprobar(Texto("cuentaMenu").Text == "1" && El<Border>("globoMenu").IsVisible, "aviso nuevo");

            Ir("Registro"); Foto("4-registro");
            buscar.Text = "8.8.4.4"; Comprobar(Filas(registro).Count == 3, "buscar: " + Filas(registro).Count);
            buscar.Text = "nada"; Comprobar(Texto("vacioRegistro").Visibility == Visibility.Visible, "buscar sin resultados"); buscar.Text = "";

            Ir("Bloqueos");
            Comprobar(!soltar.IsEnabled, "se puede desbloquear sin marcar");
            bloqueos.SelectedItem = Filas(bloqueos).First(r => r.Direccion == "8.8.4.4");
            await LeerDatos(); Comprobar(bloqueos.SelectedItems.Count == 1, "perdió lo marcado al actualizar");
            Foto("2-bloqueos");
            await Pulsar(soltar);
            Comprobar(Filas(bloqueos).Count == 1 && Filas(bloqueos)[0].Direccion == "2a00:1450::9" && Texto("avisoTexto").Text.StartsWith("Desbloqueado"), "desbloquear");

            Ir("Redes");
            string buenas = redes.Text;
            redes.Text = "192.168.1.0/24\r\n2001:db8:10:20::/64"; await Pulsar(guardarRedes); Foto("6-redes");
            Comprobar(Texto("avisoTexto").Text.Contains("198.51.100.7") && redesTocadas, "dejó quitar la dirección de la sesión");
            redes.Text = buenas + "\r\n2a00:1450::/32  # sucursal"; await Pulsar(guardarRedes);
            Comprobar(!redesTocadas && redes.Text.Contains("sucursal"), "guardar redes");

            Ir("Servicios"); Comprobar(servicios.Count == 6 && !serviciosTocados, "lista de servicios: " + servicios.Count);
            servicios.First(s => s.Clave == "RDP").Poner(true, 3); servicios.First(s => s.Clave == "MySQL").Poner(false, 0);
            Comprobar(serviciosTocados, "servicios tocados"); Foto("11-servicios"); await Pulsar(guardarServicios);
            Comprobar(!serviciosTocados && corriendo && string.Join(",", servicios.Select(s => s.Texto)) == "RDP|True|3,ActiveDirectory|True|0,FTP|True|0,FileMaker|True|0,MSSQL|True|0,MySQL|False|0", "guardar servicios: " + string.Join(",", servicios.Select(s => s.Texto)));

            Ir("Ajustes"); Comprobar(fuerte.IsChecked == true && horasFuerte.Valor == 24 && otraVez.IsChecked == true, "de fábrica");
            siempre.IsChecked = true; primerFallo.IsChecked = true; await Pulsar(guardarAjustes); Foto("12-siempre");
            Comprobar(siempre.IsChecked == true && primerFallo.IsChecked == true && !ajustesTocados && Texto("detalle").Text.EndsWith("para siempre a quien insista."), "para siempre");
            siempre.IsChecked = false; horasFuerte.Valor = 48; otraVez.IsChecked = true; await Pulsar(guardarAjustes); El<ScrollViewer>("paginaAjustes").ScrollToEnd(); Foto("13-insiste");
            Comprobar(horasFuerte.Valor == 48 && otraVez.IsChecked == true && siempre.IsChecked == false, "quien insiste"); El<ScrollViewer>("paginaAjustes").ScrollToTop();
            fuerte.IsChecked = false; await Pulsar(guardarAjustes); Comprobar(fuerte.IsChecked == false && !El<StackPanel>("cajaFuerte").IsVisible, "sin segundo bloqueo");

            Comprobar(avisaVersion.IsChecked == true && (string)buscarVersion.Content == "Buscar ahora" && Texto("textoVersion").Text.Contains("Todavía no"), "actualizar, de fábrica: " + Texto("textoVersion").Text);
            await Pulsar(buscarVersion); El<ScrollViewer>("paginaAjustes").ScrollToEnd(); Foto("16-version");
            Comprobar(disponible == "99.0.0" && (string)buscarVersion.Content == "Actualizar" && Texto("avisoTexto").Text.Contains("99.0.0"), "buscar versión: " + disponible);
            Ir("Inicio"); Foto("17-aviso-version"); Comprobar(El<Border>("cajaVersion").IsVisible && Texto("mejorasVersion").Text == "• Mejora uno\n• Mejora dos", "aviso de versión: " + Texto("mejorasVersion").Text);
            await Pulsar(El<Button>("ahoraNo")); Comprobar(!El<Border>("cajaVersion").IsVisible && disponible == "99.0.0", "ahora no"); Ir("Ajustes");
            await Pulsar(buscarVersion); Comprobar(File.Exists(Path.Combine(args[0], "instalador.txt")) && File.ReadAllText(File.ReadAllText(Path.Combine(args[0], "instalador.txt"))) == "instalador nuevo", "bajar versión");
            avisaVersion.IsChecked = false; await Pulsar(guardarAjustes); Comprobar(avisaVersion.IsChecked == false && !ajustesTocados, "apagar el aviso de versiones");
            El<ScrollViewer>("paginaAjustes").ScrollToTop();

            Ir("Sugerencias"); for (int i = 0; i < 100 && !revisarConsejos.IsEnabled; i++) await Task.Delay(50);
            Comprobar(El<StackPanel>("listaConsejos").Children.Count == 5 && !escribirIdea.IsEnabled, "consejos: " + El<StackPanel>("listaConsejos").Children.Count + " " + Texto("resumenConsejos").Text);
            Foto("14-sugerencias"); idea.Text = "Más \"color\" & luz"; El<ScrollViewer>("paginaSugerencias").ScrollToEnd(); await Pulsar(escribirIdea); Foto("15-buzon");
            El<System.Windows.Documents.Hyperlink>("sitio").RaiseEvent(new RoutedEventArgs(System.Windows.Documents.Hyperlink.ClickEvent));
            await Pulsar(El<Button>("pedirSoporte"));
            Comprobar(File.ReadAllText(Path.Combine(args[0], "enlaces.txt")) == "mailto:contacto@beiton.mx?subject=Sugerencia%20para%20Beiton%20IDS&body=M%C3%A1s%20%22color%22%20%26%20luz%0D%0A%0D%0ABeiton%20IDS%20" + version + "\nhttps://beiton.mx\nhttps://soporte.beiton.mx\n", "enlaces");

            Ir("Ajustes"); intentos.Valor = 7; horas.Valor = 2; minutos.Valor = 30; await Pulsar(guardarAjustes); Foto("7-ajustes");
            Comprobar(intentos.Valor == 7 && horas.Valor == 2 && minutos.Valor == 30 && bloquear.IsChecked == true && !ajustesTocados, "guardar ajustes");
            El<Button>("intentosMas").RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent)); Comprobar(intentos.Valor == 8 && ajustesTocados, "botón de más");
            intentos.Valor = 99; Comprobar(intentos.Valor == 50, "tope de intentos"); intentos.Valor = 7;
            horas.Valor = 0; minutos.Valor = 0; await Pulsar(guardarAjustes); Comprobar(Texto("avisoTexto").Text.Contains("de 1 a 43200"), "bloqueo de cero minutos");
            horas.Valor = 2; minutos.Valor = 30; observar.IsChecked = true; await Pulsar(guardarAjustes);
            Comprobar(observando && Texto("modo").Text == "Observando" && intentos.Valor == 7, "volver a observar");
            bloquear.IsChecked = true; await Pulsar(guardarAjustes); Comprobar(!observando && El<Border>("cajaConfirmar").IsVisible, "volver a bloquear");

            Ir("Inicio"); await Pulsar(emergencia); Foto("8-apagado");
            Comprobar(!El<Border>("cajaConfirmar").IsVisible && !corriendo && Texto("cifra1").Text == "0" && encender.IsVisible && El<Border>("cajaProblemas").IsVisible && intentos.Valor == 7, "quitar todo");
            Ir("Bloqueos"); Foto("9-sin-bloqueos");
            Ir("Inicio"); await Pulsar(encender); Comprobar(corriendo && observando && intentos.Valor == 7, "encender"); Foto("10-observando");
        }
        catch (Exception e) { Comprobar(false, e.ToString()); }
        cerrarSinPreguntar = true;
        Close();
    }
#endif
}
