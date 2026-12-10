class Paradero {
  final int? id;
  final String nombre;
  final String referencia;
  final double latitud;
  final double longitud;
  final double radioMetros;

  Paradero({
    this.id,
    required this.nombre,
    required this.referencia,
    required this.latitud,
    required this.longitud,
    required this.radioMetros,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'nombre': nombre,
        'referencia': referencia,
        'latitud': latitud,
        'longitud': longitud,
        'radioMetros': radioMetros,
      };

  factory Paradero.fromMap(Map<String, dynamic> map) => Paradero(
        id: map['id'],
        nombre: map['nombre'],
        referencia: map['referencia'],
        latitud: map['latitud'],
        longitud: map['longitud'],
        radioMetros: map['radioMetros'],
      );
}