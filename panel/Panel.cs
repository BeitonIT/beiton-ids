// Panel de Beiton IDS. Se abre a mano, como administrador, y solo en el propio equipo: no escucha en ningún puerto.
// Lee con Lector.cs. Todo lo que cambia algo lo hacen las funciones de nucleo.ps1, que lleva dentro.
using System;
using System.Collections;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Management.Automation;
using System.Management.Automation.Runspaces;
using System.Reflection;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

static class Programa
{
    [STAThread]
    static int Main(string[] args)
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        bool primero;
        using (new Mutex(true, "BeitonIDS-panel" + (args.Length > 0 ? Guid.NewGuid().ToString() : ""), out primero))
        {
            if (!primero) { MessageBox.Show("El panel de Beiton IDS ya está abierto.", "Beiton IDS"); return 1; }
            using (var motor = new Motor())
            {
                var panel = new Panel(motor, args);
                Application.Run(panel);
                return panel.Falla ? 1 : 0;
            }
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

    public async Task<PSObject> Correr(string funcion, Dictionary<string, object> datos)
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
                    if (!espera.AsyncWaitHandle.WaitOne(TimeSpan.FromMinutes(3)))
                    {
                        ps.BeginStop(null, null);
                        espacio = null;   // el siguiente intento empieza limpio
                        throw new TimeoutException("Windows no contestó en 3 minutos.");
                    }
                    return ps.EndInvoke(espera).LastOrDefault();
                }
            });
        }
        finally { turno.Release(); }
    }

    public void Dispose() { if (espacio != null) espacio.Dispose(); }
}

sealed class Panel : Form
{
    static readonly Color Oscuro = Color.FromArgb(24, 38, 52);
    static readonly Color Elegido = Color.FromArgb(44, 66, 88);
    static readonly Color Verde = Color.FromArgb(20, 110, 50);
    static readonly Color Ambar = Color.FromArgb(150, 90, 0);
    static readonly Color Rojo = Color.FromArgb(170, 30, 30);
    static readonly Color Gris = Color.FromArgb(90, 98, 106);

    readonly Motor motor;
    readonly string[] args;
    readonly Dictionary<string, Control> paginas = new Dictionary<string, Control>();
    readonly Dictionary<string, Button> menu = new Dictionary<string, Button>();
    readonly TableLayoutPanel contenido = new TableLayoutPanel { Dock = DockStyle.Fill, BackColor = Color.White, ColumnCount = 1, RowCount = 1 };
    readonly Label aviso = new Label { Dock = DockStyle.Bottom, AutoSize = false, Height = 44, Padding = new Padding(20, 4, 20, 4), TextAlign = ContentAlignment.MiddleLeft, BackColor = Color.White };
    readonly ProgressBar avance = new ProgressBar { Dock = DockStyle.Bottom, Height = 5, Style = ProgressBarStyle.Marquee, Visible = false };
    readonly System.Windows.Forms.Timer reloj = new System.Windows.Forms.Timer { Interval = 15000 };

    readonly Label modo = new Label { AutoSize = true, Font = new Font("Segoe UI Semibold", 15f) };
    readonly Label detalle = new Label { AutoSize = true, MaximumSize = new Size(700, 0), ForeColor = Gris };
    readonly Label problemas = new Label { AutoSize = true, MaximumSize = new Size(700, 0), Margin = new Padding(3, 10, 3, 10) };
    readonly Label[] cifras = new Label[3];
    readonly Button emergencia = Boton("Quitar todos los bloqueos");
    readonly Button encender = Boton("Volver a observar");
    readonly DataGridView bloqueos = Tabla("Dirección", 150, "Servicio", 75, "Usuario", 130, "Intentos", 70, "Desde", 150, "Hasta", 150);
    readonly Button soltar = Boton("Desbloquear");
    readonly Label sinBloqueos = new Label { AutoSize = true, ForeColor = Gris };
    readonly DataGridView registro = Tabla("Fecha", 165, "Qué pasó", 190, "Dirección", 150, "Servicio", 80, "Usuario", 130);
    readonly DataGridView avisos = Tabla("Fecha", 165, "Aviso", 190, "Dirección", 190, "Usuario", 160);
    readonly Label resumenAvisos = new Label { AutoSize = true, ForeColor = Gris };
    readonly Button vistos = Boton("Marcar como vistos");
    readonly Font negrita = new Font("Segoe UI", 9.75f, FontStyle.Bold);
    readonly NotifyIcon globo = new NotifyIcon();
    readonly TextBox buscar = new TextBox { Width = 260, AccessibleName = "Buscar en el registro" };
    readonly TextBox redes = new TextBox { Multiline = true, AcceptsReturn = true, ScrollBars = ScrollBars.Both, WordWrap = false, Font = new Font("Consolas", 10f), Dock = DockStyle.Fill, AccessibleName = "Redes seguras" };
    readonly Button guardarRedes = Boton("Guardar");
    readonly RadioButton observar = new RadioButton { AutoSize = true, Text = "Solo observar: anota los intentos y no bloquea a nadie" };
    readonly RadioButton bloquear = new RadioButton { AutoSize = true, Text = "Bloquear a quien falle demasiadas veces" };
    readonly NumericUpDown intentos = new NumericUpDown { Minimum = 3, Maximum = 50, Width = 70, AccessibleName = "Intentos fallidos" };
    readonly NumericUpDown horas = new NumericUpDown { Minimum = 0, Maximum = 720, Width = 70, AccessibleName = "Horas de bloqueo" };
    readonly NumericUpDown minutos = new NumericUpDown { Minimum = 0, Maximum = 59, Width = 70, AccessibleName = "Minutos de bloqueo" };
    readonly TextBox miDireccion = new TextBox { Width = 220, AccessibleName = "Tu dirección" };
    readonly Label pideDireccion = new Label { AutoSize = true, MaximumSize = new Size(680, 0), Text = "No se pudo saber desde qué dirección estás conectado. Escríbela para no dejarte fuera:" };
    readonly Button guardarAjustes = Boton("Guardar");

    List<Suceso> sucesos = new List<Suceso>();
    DateTime visto = DateTime.MinValue, ultimoAviso = DateTime.MinValue, avisado = DateTime.MaxValue;
    string textoGlobo = "";
    string motorCarpeta, baseDatos;
    bool observando = true, corriendo, ocupado, cambiandoCampos, redesTocadas, ajustesTocados;
    public bool Falla = false;

    public Panel(Motor motor, string[] args)
    {
        this.motor = motor;
        this.args = args;
        Text = "Beiton IDS";
        Font = new Font("Segoe UI", 9.75f);
        AutoScaleDimensions = new SizeF(96, 96);
        AutoScaleMode = AutoScaleMode.Dpi;
        ClientSize = new Size(1040, 620);
        MinimumSize = new Size(960, 540);
        StartPosition = FormStartPosition.CenterScreen;
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);

        contenido.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        contenido.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        contenido.Padding = new Padding(20, 16, 20, 8);
        var lado = new FlowLayoutPanel { Dock = DockStyle.Left, Width = 180, BackColor = Oscuro, FlowDirection = FlowDirection.TopDown, WrapContents = false };
        lado.Controls.Add(new Label { Text = "Beiton IDS", ForeColor = Color.White, Font = new Font("Segoe UI Semibold", 14f), AutoSize = true, Margin = new Padding(16, 18, 0, 18) });
        Controls.Add(contenido);
        Controls.Add(aviso);
        Controls.Add(avance);
        Controls.Add(lado);

        Pagina(lado, "Inicio", Inicio());
        Pagina(lado, "Bloqueos", Bloqueos());
        Pagina(lado, "Avisos", Avisos());
        Pagina(lado, "Registro", Registro());
        Pagina(lado, "Redes seguras", Redes());
        Pagina(lado, "Ajustes", Ajustes());
        Ir("Inicio");

        globo.Icon = Icon;
        globo.Text = "Beiton IDS";
        EventHandler abrir = delegate { if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal; Activate(); Ir("Avisos"); };
        globo.BalloonTipClicked += abrir;
        globo.Click += abrir;
        globo.Visible = args.Length == 0;
        reloj.Tick += async delegate { if (!ocupado) await LeerDatos(); };
        Shown += async delegate
        {
            await Hacer("Leyendo…", null, null, null);
            reloj.Start();
#if PRUEBA
            if (args.Length > 0) await Automatico();
#endif
        };
        FormClosing += delegate(object s, FormClosingEventArgs e)
        {
            if (e.CloseReason != CloseReason.UserClosing) return;
            if (ocupado) { Decir("Espera a que termine.", Ambar); e.Cancel = true; }
            else if ((redesTocadas || ajustesTocados) && !Confirmar("Hay cambios sin guardar. ¿Cerrar de todos modos?")) e.Cancel = true;
        };
        FormClosed += delegate { reloj.Stop(); globo.Dispose(); };
    }

    // ---------- Páginas ----------

    static Button Boton(string texto) { return new Button { Text = texto, AutoSize = true, MinimumSize = new Size(110, 32), FlatStyle = FlatStyle.System, Margin = new Padding(3, 3, 8, 3) }; }
    static Label Texto(string texto) { return new Label { Text = texto, AutoSize = true, MaximumSize = new Size(700, 0), Margin = new Padding(3, 3, 3, 10), ForeColor = Gris }; }

    static DataGridView Tabla(params object[] columnas)
    {
        var t = new DataGridView
        {
            Dock = DockStyle.Fill, ReadOnly = true, AllowUserToAddRows = false, AllowUserToDeleteRows = false, AllowUserToResizeRows = false, RowHeadersVisible = false,
            SelectionMode = DataGridViewSelectionMode.FullRowSelect, BackgroundColor = Color.White, BorderStyle = BorderStyle.FixedSingle, GridColor = Color.FromArgb(225, 229, 233),
            CellBorderStyle = DataGridViewCellBorderStyle.SingleHorizontal, EnableHeadersVisualStyles = false, ColumnHeadersBorderStyle = DataGridViewHeaderBorderStyle.None,
            ColumnHeadersHeightSizeMode = DataGridViewColumnHeadersHeightSizeMode.AutoSize, AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill
        };
        t.ColumnHeadersDefaultCellStyle.BackColor = t.ColumnHeadersDefaultCellStyle.SelectionBackColor = Color.FromArgb(240, 243, 246);
        t.ColumnHeadersDefaultCellStyle.SelectionForeColor = Color.Black;
        t.DefaultCellStyle.SelectionBackColor = Color.FromArgb(207, 224, 240);
        t.DefaultCellStyle.SelectionForeColor = Color.Black;
        for (int i = 0; i < columnas.Length; i += 2)
            t.Columns.Add(new DataGridViewTextBoxColumn { HeaderText = (string)columnas[i], FillWeight = (int)columnas[i + 1], MinimumWidth = 50 });
        return t;
    }

    // Renglones de arriba abajo; el que se marca toma el espacio que sobra.
    static TableLayoutPanel Hoja(string titulo, int crece, params Control[] cosas)
    {
        var h = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, AutoScroll = crece < 0 };
        h.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        h.Controls.Add(new Label { Text = titulo, AutoSize = true, Font = new Font("Segoe UI Semibold", 15f), Margin = new Padding(3, 0, 3, 8) }, 0, 0);
        h.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        for (int i = 0; i < cosas.Length; i++)
        {
            h.RowStyles.Add(i == crece ? new RowStyle(SizeType.Percent, 100) : new RowStyle(SizeType.AutoSize));
            h.Controls.Add(cosas[i], 0, i + 1);
        }
        if (crece < 0) { h.RowStyles.Add(new RowStyle(SizeType.Percent, 100)); h.Controls.Add(new Label(), 0, cosas.Length + 1); }
        return h;
    }

    static FlowLayoutPanel Fila(params Control[] cosas)
    {
        var f = new FlowLayoutPanel { AutoSize = true, WrapContents = false, Margin = new Padding(0, 6, 0, 6) };
        foreach (var c in cosas) { if (c is Label) c.Margin = new Padding(3, 9, 3, 3); f.Controls.Add(c); }
        return f;
    }

    void Pagina(Control lado, string nombre, Control hoja)
    {
        var b = new Button { Text = nombre, Width = 180, Height = 42, FlatStyle = FlatStyle.Flat, ForeColor = Color.White, BackColor = Oscuro, TextAlign = ContentAlignment.MiddleLeft, Padding = new Padding(14, 0, 0, 0), Margin = new Padding(0) };
        b.FlatAppearance.BorderSize = 0;
        b.FlatAppearance.MouseOverBackColor = Elegido;
        b.Click += delegate { Ir(nombre); };
        lado.Controls.Add(b);
        menu[nombre] = b;
        paginas[nombre] = hoja;
    }

    void Ir(string nombre)
    {
        contenido.SuspendLayout();
        contenido.Controls.Clear();
        contenido.Controls.Add(paginas[nombre], 0, 0);
        contenido.ResumeLayout();
        foreach (var m in menu) m.Value.BackColor = m.Key == nombre ? Elegido : Oscuro;
    }

    Control Inicio()
    {
        var fila = new FlowLayoutPanel { AutoSize = true, WrapContents = false, Margin = new Padding(0, 14, 0, 6) };
        string[] nombres = { "Direcciones bloqueadas ahora", "Intentos fallidos en 24 horas", "Direcciones distintas en 24 horas" };
        for (int i = 0; i < 3; i++)
        {
            var caja = new TableLayoutPanel { Width = 232, Height = 92, BackColor = Color.FromArgb(240, 243, 246), Margin = new Padding(3, 3, 12, 3), Padding = new Padding(10, 8, 6, 6) };
            cifras[i] = new Label { Text = "–", AutoSize = true, Font = new Font("Segoe UI Semibold", 20f) };
            caja.Controls.Add(cifras[i], 0, 0);
            caja.Controls.Add(new Label { Text = nombres[i], AutoSize = true, ForeColor = Gris, Font = new Font("Segoe UI", 8.25f), Margin = new Padding(3, 0, 0, 0) }, 0, 1);
            fila.Controls.Add(caja);
        }
        var actualizar = Boton("Actualizar");
        actualizar.Click += async delegate { await Hacer("Leyendo…", null, null, null); };
        emergencia.Click += async delegate
        {
            if (Confirmar("Se sueltan todas las direcciones y el servicio queda apagado, también después de reiniciar, hasta que lo vuelvas a encender.\n\n¿Quitar todos los bloqueos?"))
                await Hacer("Quitando los bloqueos…", "Clear-Bloqueos", null, "Listo: no queda ningún bloqueo y el servicio está apagado.");
        };
        encender.Click += async delegate { await Hacer("Encendiendo…", "Resume-Observacion", null, "El servicio está observando: no bloquea a nadie."); };
        encender.Visible = false;
        return Hoja("Inicio", -1, modo, detalle, fila, problemas, Fila(actualizar, encender, emergencia));
    }

    Control Bloqueos()
    {
        soltar.Enabled = false;
        bloqueos.SelectionChanged += delegate { soltar.Enabled = !ocupado && corriendo && bloqueos.SelectedRows.Count > 0; };
        soltar.Click += async delegate
        {
            var elegidas = bloqueos.SelectedRows.Cast<DataGridViewRow>().Select(f => (string)f.Cells[0].Value).ToArray();
            if (elegidas.Length == 0) return;
            string cuales = elegidas.Length == 1 ? elegidas[0] : elegidas.Length + " direcciones";
            if (Confirmar("¿Desbloquear " + cuales + "?\n\nSi vuelve a fallar se bloquea otra vez. Para que nunca se bloquee, agrégala en Redes seguras."))
                await Hacer("Desbloqueando… puede tardar medio minuto.", "Unblock-Direcciones", new Dictionary<string, object> { { "Direcciones", elegidas } }, "Desbloqueado: " + cuales + ".");
        };
        return Hoja("Bloqueos", 1, sinBloqueos, bloqueos, Fila(soltar));
    }

    Control Avisos()
    {
        vistos.Click += async delegate { await Hacer("Guardando…", "Set-AvisosVistos", new Dictionary<string, object> { { "Hasta", ultimoAviso } }, "Avisos vistos."); };
        return Hoja("Avisos", 1, resumenAvisos, avisos, Fila(vistos));
    }

    Control Registro()
    {
        buscar.TextChanged += delegate { PintarRegistro(); };
        return Hoja("Registro", 1, Fila(new Label { Text = "Buscar", AutoSize = true }, buscar), registro);
    }

    Control Redes()
    {
        redes.TextChanged += delegate { if (!cambiandoCampos) redesTocadas = true; };
        guardarRedes.Click += async delegate { await Guardar(!observando, "Redes seguras guardadas."); };
        return Hoja("Redes seguras", 1, Texto("Nunca se bloquean. Una por renglón: una dirección o una red, como 192.168.1.0/24. Lo que va después de # es una nota. " +
            "No se guarda si falta la red de este equipo o la dirección desde la que estás conectado."), redes, Fila(guardarRedes));
    }

    Control Ajustes()
    {
        EventHandler toca = delegate { if (!cambiandoCampos) ajustesTocados = true; };
        observar.CheckedChanged += toca;
        intentos.ValueChanged += toca; horas.ValueChanged += toca; minutos.ValueChanged += toca;
        guardarAjustes.Click += async delegate
        {
            if (bloquear.Checked && observando && !Confirmar("Se va a empezar a bloquear. Estas redes nunca se bloquean:\n\n" + redes.Text.Trim() + "\n\n¿Están todas las direcciones desde donde se administra este equipo?")) return;
            await Guardar(bloquear.Checked, bloquear.Checked ? "Guardado. El bloqueo está activo en unos 15 segundos." : "Guardado. Solo observa: no bloquea a nadie.");
        };
        pideDireccion.Visible = miDireccion.Visible = false;
        return Hoja("Ajustes", -1, observar, bloquear,
            Fila(new Label { Text = "Bloquear después de", AutoSize = true }, intentos, new Label { Text = "intentos fallidos", AutoSize = true }),
            Fila(new Label { Text = "Durante", AutoSize = true }, horas, new Label { Text = "horas y", AutoSize = true }, minutos, new Label { Text = "minutos", AutoSize = true }),
            Texto("Al bloquear se cierran todos los puertos de este equipo a esa dirección."), pideDireccion, miDireccion, Fila(guardarAjustes));
    }

    // ---------- Datos ----------

    static string Dato(PSObject o, string nombre) { var p = o.Properties[nombre]; return p == null || p.Value == null ? "" : p.Value.ToString(); }
    static bool Si(PSObject o, string nombre) { return Dato(o, nombre) == "True"; }

    async Task LeerEstado()
    {
        var e = await motor.Correr("Get-PanelIDS", null);
        motorCarpeta = Dato(e, "Motor");
        baseDatos = Dato(e, "BaseDatos");
        observando = Si(e, "Observando");
        corriendo = Si(e, "Corriendo");
        modo.Text = corriendo ? Dato(e, "Modo") : "Apagado";
        modo.ForeColor = !corriendo ? Rojo : observando ? Ambar : Verde;
        detalle.Text = "Beiton IDS " + Dato(e, "VersionIDS") + " · IPBan " + Dato(e, "Version") + (corriendo ? " · " + Dato(e, "MemoriaMB") + " MB de memoria" : "");
        var lista = new List<string>();
        var crudos = e.Properties["Problemas"].Value;
        if (crudos is PSObject) crudos = ((PSObject)crudos).BaseObject;
        if (crudos is IEnumerable) foreach (var p in (IEnumerable)crudos) lista.Add("• " + p);
        problemas.Text = lista.Count == 0 ? "Sin problemas." : string.Join("\n", lista);
        problemas.ForeColor = lista.Count == 0 ? Verde : Rojo;
        encender.Visible = !corriendo;
        DateTime fecha;
        visto = DateTime.TryParseExact(Dato(e, "AvisosVistos"), "yyyy-MM-dd HH:mm:ss", System.Globalization.CultureInfo.InvariantCulture, System.Globalization.DateTimeStyles.None, out fecha) ? fecha : DateTime.MinValue;
        cambiandoCampos = true;
        try
        {
            if (!redesTocadas) redes.Text = Dato(e, "Redes").Replace("\r\n", "\n").Replace("\n", "\r\n");
            if (!ajustesTocados)
            {
                observar.Checked = observando;
                bloquear.Checked = !observando;
                int m = int.Parse(Dato(e, "Minutos"));
                horas.Value = Math.Min(720, m / 60);
                minutos.Value = m % 60;
                intentos.Value = Math.Max(3, Math.Min(50, int.Parse(Dato(e, "Intentos"))));
            }
        }
        finally { cambiandoCampos = false; }
        pideDireccion.Visible = miDireccion.Visible = Dato(e, "Sesion") == "Desconocida";
    }

    async Task LeerDatos()
    {
        if (motorCarpeta == null) return;
        try
        {
            string carpeta = motorCarpeta, archivo = baseDatos;
            var bloq = await Task.Run(() => Lector.Bloqueos(archivo));
            sucesos = await Task.Run(() => Lector.Registro(carpeta, 20000));
            var marcadas = new HashSet<string>(bloqueos.SelectedRows.Cast<DataGridViewRow>().Select(f => (string)f.Cells[0].Value));
            Llenar(bloqueos, bloq.Select(b => new object[] { b.Direccion, b.Servicio, b.Usuario, b.Intentos, b.Desde.ToString("dd/MM/yyyy HH:mm"), b.Hasta.HasValue ? b.Hasta.Value.ToString("dd/MM/yyyy HH:mm") : "Sin fecha" }));
            foreach (DataGridViewRow f in bloqueos.Rows) f.Selected = marcadas.Contains((string)f.Cells[0].Value);
            sinBloqueos.Text = bloq.Count == 0 ? (observando ? "No hay direcciones bloqueadas. Está observando: no bloquea a nadie." : "No hay direcciones bloqueadas.") : bloq.Count + (bloq.Count == 1 ? " dirección bloqueada" : " direcciones bloqueadas") + ". Marca las que quieras soltar.";
            var hoy = sucesos.Where(s => s.Cuando > DateTime.Now.AddDays(-1) && s.Que.StartsWith("Intento")).ToList();
            cifras[0].Text = bloq.Count.ToString("N0");
            cifras[1].Text = hoy.Count.ToString("N0") + (sucesos.Count >= 20000 ? "+" : "");
            cifras[2].Text = hoy.Select(s => s.Direccion).Distinct().Count().ToString("N0");
            PintarRegistro();
            PintarAvisos();
        }
        catch (Exception e) { Decir("No se pudo leer lo que anota IPBan: " + e.Message, Rojo); }
    }

    static void Llenar(DataGridView t, IEnumerable<object[]> filas)
    {
        int arriba = t.FirstDisplayedScrollingRowIndex;
        t.SuspendLayout();
        t.Rows.Clear();
        foreach (var f in filas) t.Rows.Add(f);
        t.ClearSelection();
        if (arriba > 0 && arriba < t.Rows.Count) t.FirstDisplayedScrollingRowIndex = arriba;
        t.ResumeLayout();
    }

    void PintarAvisos()
    {
        // Lo más nuevo va primero.
        var lista = sucesos.Where(s => s.Que == "Bloqueo" || s.Que.StartsWith("Desbloqueo")).ToList();
        ultimoAviso = lista.Count == 0 ? visto : lista.Max(s => s.Cuando);
        int nuevos = lista.Count(s => s.Cuando > visto);
        Llenar(avisos, lista.Take(1000).Select(s => new object[] { s.Cuando.ToString("dd/MM/yyyy HH:mm:ss"), s.Que, s.Direccion, s.Usuario }));
        for (int i = 0; i < avisos.Rows.Count; i++) if (lista[i].Cuando > visto) avisos.Rows[i].DefaultCellStyle.Font = negrita;
        resumenAvisos.Text = lista.Count == 0 ? "Aquí sale cada bloqueo y desbloqueo. Todavía no hay ninguno." : nuevos == 0 ? "No hay avisos nuevos." : nuevos == 1 ? "1 aviso nuevo, en negritas." : nuevos + " avisos nuevos, en negritas.";
        vistos.Enabled = nuevos > 0;
        menu["Avisos"].Text = nuevos == 0 ? "Avisos" : "Avisos (" + (nuevos > 999 ? "999+" : nuevos.ToString()) + ")";

        // Al abrir no se avisa de lo anterior: para eso está el contador. Después, un solo aviso por vuelta.
        var recientes = lista.Where(s => s.Que == "Bloqueo" && s.Cuando > avisado).ToList();
        if (recientes.Count > 0)
        {
            textoGlobo = recientes.Count == 1 ? "Se bloqueó " + recientes[0].Direccion + "." : "Se bloquearon " + recientes.Count + " direcciones.";
            if (globo.Visible) globo.ShowBalloonTip(10000, "Beiton IDS", textoGlobo, ToolTipIcon.Warning);
        }
        avisado = ultimoAviso;
    }

    void PintarRegistro()
    {
        string b = buscar.Text.Trim();
        Llenar(registro, sucesos.Where(s => b.Length == 0 || (s.Direccion + " " + s.Usuario + " " + s.Que + " " + s.Servicio).IndexOf(b, StringComparison.CurrentCultureIgnoreCase) >= 0)
            .Take(1000).Select(s => new object[] { s.Cuando.ToString("dd/MM/yyyy HH:mm:ss"), s.Que, s.Direccion, s.Servicio, s.Usuario }));
    }

    // ---------- Acciones ----------

    async Task Guardar(bool conBloqueo, string bien)
    {
        int total = (int)(horas.Value * 60 + minutos.Value);
        if (await Hacer("Guardando…", "Set-ConfiguracionIDS", new Dictionary<string, object> {
            { "TextoRedes", redes.Text }, { "Bloquear", conBloqueo }, { "MinutosBloqueo", total }, { "Intentos", (int)intentos.Value }, { "MiDireccion", miDireccion.Text.Trim() } }, null))
        {
            redesTocadas = ajustesTocados = false;
            await Hacer("Leyendo…", null, null, bien);
        }
    }

    async Task<bool> Hacer(string mientras, string funcion, Dictionary<string, object> datos, string bien)
    {
        if (ocupado) return false;
        ocupado = true;
        contenido.Enabled = false;
        avance.Visible = true;
        Decir(mientras, Gris);
        string falla = null;
        try { if (funcion != null) await motor.Correr(funcion, datos); }
        catch (Exception e) { falla = e.Message; }
        // Aunque falle se vuelve a leer: pudo cambiar una parte.
        try { await LeerEstado(); await LeerDatos(); }
        catch (Exception e) { if (falla == null) falla = "No se pudo leer el estado: " + e.Message; }
        ocupado = false;
        contenido.Enabled = true;
        avance.Visible = false;
        soltar.Enabled = corriendo && bloqueos.SelectedRows.Count > 0;
        Decir(falla ?? bien ?? "", falla != null ? Rojo : Verde);
        return falla == null;
    }

    void Decir(string texto, Color color)
    {
        aviso.ForeColor = color;
        aviso.Text = texto;
        aviso.Height = Math.Max(LogicalAPixeles(44), TextRenderer.MeasureText(texto, aviso.Font, new Size(aviso.Width - 40, 0), TextFormatFlags.WordBreak).Height + 14);
    }

    int LogicalAPixeles(int n) { using (var g = CreateGraphics()) return (int)(n * g.DpiX / 96); }

    bool Confirmar(string texto)
    {
#if PRUEBA
        if (args.Length > 0) { File.AppendAllText(Path.Combine(args[0], "confirmaciones.txt"), texto + "\n----\n"); return true; }
#endif
        return MessageBox.Show(this, texto, "Beiton IDS", MessageBoxButtons.OKCancel, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) == DialogResult.OK;
    }

#if PRUEBA
    protected override bool ShowWithoutActivation { get { return args.Length > 0; } }
    protected override void OnLoad(EventArgs e)
    {
        base.OnLoad(e);
        if (args.Length > 0) { ShowInTaskbar = false; Location = new Point(-20000, -20000); }
    }

    void Foto(string nombre)
    {
        Refresh();
        using (var b = new Bitmap(Width, Height)) { DrawToBitmap(b, new Rectangle(0, 0, Width, Height)); b.Save(Path.Combine(args[0], nombre + ".png")); }
    }
    void Comprobar(bool bien, string que) { if (!bien) { Falla = true; File.AppendAllText(Path.Combine(args[0], "fallas.txt"), que + " [" + aviso.Text + "]\n"); } }
    async Task Pulsar(Button b)
    {
        Comprobar(b.Enabled, b.Text + " no se puede presionar");
        b.PerformClick();
        for (int i = 0; i < 400; i++) { await Task.Delay(50); if (!ocupado) { await Task.Delay(50); if (!ocupado) return; } }
        Comprobar(false, b.Text + " no terminó");
    }

    async Task Automatico()
    {
        try
        {
            Ir("Inicio"); Foto("1-inicio");
            Comprobar(modo.Text == "Bloqueo activo" && cifras[0].Text == "2" && problemas.Text == "Sin problemas.", "inicio: " + modo.Text + " " + cifras[0].Text + " " + problemas.Text);
            Comprobar(cifras[1].Text == "3" && cifras[2].Text == "2", "cifras: " + cifras[1].Text + " " + cifras[2].Text);
            Ir("Avisos"); Foto("8-avisos");
            Comprobar(menu["Avisos"].Text == "Avisos (1)" && avisos.Rows.Count == 1 && textoGlobo == "", "avisos: " + menu["Avisos"].Text + " " + textoGlobo);
            await Pulsar(vistos);
            Comprobar(menu["Avisos"].Text == "Avisos" && !vistos.Enabled && avisos.Rows.Count == 1, "avisos vistos: " + menu["Avisos"].Text);
            File.AppendAllText(Path.Combine(motorCarpeta, "logfile.txt"), DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + ".0001|WARN|IPBan|Banning ip address: 9.9.9.9, user name: x, config blacklisted: False, count: 5, extra info: , duration: 01:00:00\n");
            await LeerDatos();
            Comprobar(menu["Avisos"].Text == "Avisos (1)" && textoGlobo == "Se bloqueó 9.9.9.9.", "aviso nuevo: " + menu["Avisos"].Text + " " + textoGlobo);
            textoGlobo = ""; await LeerDatos(); Comprobar(textoGlobo == "", "repitió el aviso");
            Ir("Registro"); Foto("3-registro");
            buscar.Text = "8.8.4.4"; Comprobar(registro.Rows.Count == 3, "buscar: " + registro.Rows.Count); buscar.Text = "";
            Ir("Bloqueos");
            foreach (DataGridViewRow f in bloqueos.Rows) f.Selected = (string)f.Cells[0].Value == "8.8.4.4";
            Foto("2-bloqueos");
            await Pulsar(soltar);
            Comprobar(bloqueos.Rows.Count == 1 && (string)bloqueos.Rows[0].Cells[0].Value == "2a00:1450::9" && aviso.Text.StartsWith("Desbloqueado"), "desbloquear");
            Ir("Redes seguras"); Foto("4-redes");
            string buenas = redes.Text;
            redes.Text = "192.168.1.0/24\r\n2001:db8:10:20::/64"; await Pulsar(guardarRedes); Foto("5-redes-error");
            Comprobar(aviso.Text.Contains("198.51.100.7") && redesTocadas, "dejó quitar la dirección de la sesión");
            redes.Text = buenas + "\r\n2a00:1450::/32  # sucursal"; await Pulsar(guardarRedes);
            Comprobar(!redesTocadas && redes.Text.Contains("sucursal"), "guardar redes");
            Ir("Ajustes"); intentos.Value = 7; horas.Value = 2; minutos.Value = 30; await Pulsar(guardarAjustes); Foto("6-ajustes");
            Comprobar(intentos.Value == 7 && horas.Value == 2 && minutos.Value == 30 && bloquear.Checked && !ajustesTocados, "guardar ajustes");
            horas.Value = 0; minutos.Value = 0; await Pulsar(guardarAjustes); Comprobar(aviso.Text.Contains("de 1 a 43200"), "bloqueo de cero minutos");
            horas.Value = 2; minutos.Value = 30; observar.Checked = true; await Pulsar(guardarAjustes);
            Comprobar(observando && modo.Text.StartsWith("Observación") && intentos.Value == 7, "volver a observar");
            Ir("Inicio"); await Pulsar(emergencia); Foto("7-apagado");
            Comprobar(!corriendo && cifras[0].Text == "0" && encender.Visible && intentos.Value == 7, "quitar todo");
            await Pulsar(encender); Comprobar(corriendo && observando && intentos.Value == 7, "encender");
        }
        catch (Exception e) { Comprobar(false, e.ToString()); }
        redesTocadas = ajustesTocados = false;
        Close();
    }
#endif
}
