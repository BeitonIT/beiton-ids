// Lo que comparten las ventanas: carga el diseño que va dentro del programa.
using System.IO;
using System.Reflection;
using System.Windows;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Imaging;

static class Diseno
{
    static object Leer(string recurso)
    {
        using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream(recurso)) return XamlReader.Load(s);
    }

    public static Application Iniciar()
    {
        var app = new Application { ShutdownMode = ShutdownMode.OnMainWindowClose };
        app.Resources = (ResourceDictionary)Leer("Estilos.xaml");
        return app;
    }

    public static FrameworkElement Cargar(Window ventana, string recurso)
    {
        var raiz = (FrameworkElement)Leer(recurso);
        ventana.Content = raiz;
        ventana.FontFamily = (FontFamily)Application.Current.Resources["Letra"];
        ventana.FontSize = 14;
        ventana.Foreground = Color("Texto");
        ventana.Background = Color("Fondo");
        ventana.WindowStartupLocation = WindowStartupLocation.CenterScreen;
        TextOptions.SetTextFormattingMode(ventana, TextFormattingMode.Display);
        ventana.UseLayoutRounding = ventana.SnapsToDevicePixels = true;
        using (var i = System.Drawing.Icon.ExtractAssociatedIcon(Assembly.GetExecutingAssembly().Location))
            ventana.Icon = System.Windows.Interop.Imaging.CreateBitmapSourceFromHIcon(i.Handle, Int32Rect.Empty, BitmapSizeOptions.FromEmptyOptions());
        return raiz;
    }

    public static Brush Color(string nombre) { return (Brush)Application.Current.Resources[nombre]; }
    public static void Ver(this UIElement e, bool si) { e.Visibility = si ? Visibility.Visible : Visibility.Collapsed; }

#if PRUEBA
    // Las pruebas abren las ventanas fuera de la pantalla y sin robar el teclado.
    public static void Esconder(Window v)
    {
        v.WindowStartupLocation = WindowStartupLocation.Manual;
        v.Left = v.Top = -20000;
        v.ShowActivated = v.ShowInTaskbar = false;
    }

    public static void Foto(Window v, string archivo)
    {
        var raiz = (FrameworkElement)v.Content;
        raiz.UpdateLayout();
        v.Dispatcher.Invoke(System.Windows.Threading.DispatcherPriority.Background, new System.Action(delegate { }));
        var b = new RenderTargetBitmap((int)raiz.ActualWidth, (int)raiz.ActualHeight, 96, 96, PixelFormats.Pbgra32);
        b.Render(raiz);
        var png = new PngBitmapEncoder();
        png.Frames.Add(BitmapFrame.Create(b));
        using (var f = File.Create(archivo)) png.Save(f);
    }
#endif
}
