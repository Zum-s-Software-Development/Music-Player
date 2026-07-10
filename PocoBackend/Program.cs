using System;
using System.IO;
using System.Text;
using System.Threading.Tasks;
using Windows.Media.Control;
using InTheHand.Net.Bluetooth;
using InTheHand.Net.Sockets;
using NAudio.CoreAudioApi; // Nueva importación para el volumen

namespace PocoBackend
{
    class Program
    {
        static async Task Main(string[] args)
        {
            var sessionManager = await GlobalSystemMediaTransportControlsSessionManager.RequestAsync();
            var listener = new BluetoothListener(BluetoothService.SerialPort);
            listener.Start();
            
            // Instanciamos el controlador del dispositivo de audio maestro
            var enumerator = new MMDeviceEnumerator();
            var audioDevice = enumerator.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
            
            Console.WriteLine("Servidor Bluetooth remoto iniciado. Esperando comandos...");

            while (true)
            {
                try
                {
                    using (BluetoothClient client = listener.AcceptBluetoothClient())
                    using (Stream stream = client.GetStream())
                    {
                        Console.WriteLine($"¡POCO conectado: {client.RemoteMachineName}!");
                        
                        byte[] buffer = new byte[1024];
                        int bytesRead;

                        while ((bytesRead = stream.Read(buffer, 0, buffer.Length)) > 0)
                        {
                            string message = Encoding.UTF8.GetString(buffer, 0, bytesRead).Trim();
                            
                            // 1. Control de Volumen Exclusivo
                            if (message.StartsWith("volume:"))
                            {
                                if (float.TryParse(message.Substring(7), System.Globalization.NumberStyles.Any, System.Globalization.CultureInfo.InvariantCulture, out float vol))
                                {
                                    // Windows espera un valor flotante entre 0.0f y 1.0f
                                    audioDevice.AudioEndpointVolume.MasterVolumeLevelScalar = vol;
                                    Console.WriteLine($"Volumen ajustado al: {vol * 100}%");
                                }
                                continue; // Saltamos a la siguiente instrucción
                            }

                            // 2. Controles de Reproducción
                            var session = sessionManager.GetCurrentSession();
                            if (session == null) continue;

                            if (message == "play_pause") 
                            {
                                await session.TryTogglePlayPauseAsync();
                                Console.WriteLine("Ejecutado: Play/Pause");
                            }
                            else if (message == "next") 
                            {
                                await session.TrySkipNextAsync();
                                Console.WriteLine("Ejecutado: Siguiente");
                            }
                            else if (message == "prev") 
                            {
                                await session.TrySkipPreviousAsync();
                                Console.WriteLine("Ejecutado: Anterior");
                            }
                        }
                    }
                }
                catch (Exception ex)
                {
                    Console.WriteLine($"Conexión interrumpida: {ex.Message}");
                }
            }
        }
    }
}