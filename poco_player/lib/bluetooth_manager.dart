import 'package:flutter_blue_classic/flutter_blue_classic.dart';
import 'package:permission_handler/permission_handler.dart';

class BluetoothManager {
  final _bluetooth = FlutterBlueClassic();
  BluetoothConnection? _connection;
  final String pcBluetoothName = "DESKTOP-M5PG1F0";
  bool isConnected = false;

  // Intentará conectarse silenciosamente en segundo plano
  Future<void> connectToPC() async {
    Map<Permission, PermissionStatus> statuses = await [
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
    ].request();

    if (statuses[Permission.bluetoothConnect] != PermissionStatus.granted ||
        statuses[Permission.bluetoothScan] != PermissionStatus.granted) {
      print("Permisos BT denegados.");
      return;
    }

    try {
      List<BluetoothDevice> devices = await _bluetooth.bondedDevices ?? [];
      BluetoothDevice? targetDevice;

      for (var device in devices) {
        if ((device.name ?? "").trim().toUpperCase().contains(pcBluetoothName.trim().toUpperCase())) {
          targetDevice = device;
          break;
        }
      }

      if (targetDevice != null) {
        _connection = await _bluetooth.connect(targetDevice.address);
        if (_connection != null && _connection!.isConnected) {
          isConnected = true;
          print("✅ Conectado a la PC en segundo plano");

          _connection!.input?.listen((_) {}).onDone(() {
            isConnected = false;
            print("❌ PC desconectada.");
          });
        }
      }
    } catch (e) {
      print("Error BT en segundo plano: $e");
    }
  }

  void sendCommand(String cmd) {
    if (_connection != null && _connection!.isConnected) {
      _connection!.writeString("$cmd\n");
    }
  }

  void dispose() {
    _connection?.dispose();
  }
}