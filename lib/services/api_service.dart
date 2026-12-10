import 'dart:convert';
import 'package:http/http.dart' as http;

typedef LugarArequipa = Map<String, dynamic>;

/// Servicio encargado de consultar lugares en Arequipa usando la API pública
/// de OpenStreetMap (Nominatim).
class ApiService {
  Future<List<LugarArequipa>> buscarLugarArequipa(String consulta) async {
    final url = Uri.parse(
      'https://nominatim.openstreetmap.org/search?q=${Uri.encodeComponent("$consulta, Arequipa, Peru")}&format=json&limit=5',
    );

    final response = await http.get(
      url,
      headers: {
        // Nominatim exige identificar la aplicación mediante User-Agent.
        'User-Agent': 'DespiertaAQP_App/1.0',
      },
    ).timeout(const Duration(seconds: 8));

    if (response.statusCode == 200) {
      final List data = json.decode(response.body);
      final List<LugarArequipa> resultados = [];

      for (final item in data) {
        resultados.add({
          'display_name': item['display_name'],
          'lat': double.parse(item['lat'].toString()),
          'lon': double.parse(item['lon'].toString()),
        });
      }
      return resultados;
    } else {
      throw Exception('Error al consultar la API (${response.statusCode})');
    }
  }
}