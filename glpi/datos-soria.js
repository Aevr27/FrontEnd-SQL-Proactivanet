// Categorias SorIA de la hoja "Phiqus" de "Matriz Categorias Soria.xlsx"
// (14 rutas) mas sus niveles padre, que el cargador exige porque un padre
// tiene que existir en GLPI o venir antes en el mismo archivo.
// Los padres van con todas las "Visible en ..." en No: son agrupadores, no
// se eligen en un ticket; las 14 hojas van en Si.
// id_phiqus es el identificador que trae esa hoja: no se sabe a que sistema
// pertenece, por eso solo se muestra y no se envia a GLPI.
window.SORIA_PHIQUS = [
  {
    "ruta": "Soria",
    "id_phiqus": "",
    "incidente": "No",
    "solicitud": "No",
    "problema": "No",
    "cambio": "No",
    "visible_autoservicio": "No"
  },
  {
    "ruta": "Soria > Básculas",
    "id_phiqus": "",
    "incidente": "No",
    "solicitud": "No",
    "problema": "No",
    "cambio": "No",
    "visible_autoservicio": "No"
  },
  {
    "ruta": "Soria > Caja General",
    "id_phiqus": "",
    "incidente": "No",
    "solicitud": "No",
    "problema": "No",
    "cambio": "No",
    "visible_autoservicio": "No"
  },
  {
    "ruta": "Soria > Fallas de equipos o dispositivos",
    "id_phiqus": "d140ebc1-0a59-4fd9-bbb8-15d10df9e10e",
    "incidente": "Sí",
    "solicitud": "Sí",
    "problema": "Sí",
    "cambio": "Sí",
    "visible_autoservicio": "Sí"
  },
  {
    "ruta": "Soria > Fenix_WMS",
    "id_phiqus": "",
    "incidente": "No",
    "solicitud": "No",
    "problema": "No",
    "cambio": "No",
    "visible_autoservicio": "No"
  },
  {
    "ruta": "Soria > Punto de Venta",
    "id_phiqus": "",
    "incidente": "No",
    "solicitud": "No",
    "problema": "No",
    "cambio": "No",
    "visible_autoservicio": "No"
  },
  {
    "ruta": "Soria > SAP",
    "id_phiqus": "",
    "incidente": "No",
    "solicitud": "No",
    "problema": "No",
    "cambio": "No",
    "visible_autoservicio": "No"
  },
  {
    "ruta": "Soria > Usuarios RED",
    "id_phiqus": "",
    "incidente": "No",
    "solicitud": "No",
    "problema": "No",
    "cambio": "No",
    "visible_autoservicio": "No"
  },
  {
    "ruta": "Soria > Básculas > Carga de precios",
    "id_phiqus": "ca5ddfb8-8190-4ace-82ca-7032d110f05c",
    "incidente": "Sí",
    "solicitud": "Sí",
    "problema": "Sí",
    "cambio": "Sí",
    "visible_autoservicio": "Sí"
  },
  {
    "ruta": "Soria > Caja General > Incidencia con Cierre de Conciliaciones",
    "id_phiqus": "a64b8460-551d-4e3f-9cfb-86ed064b1fa8",
    "incidente": "Sí",
    "solicitud": "Sí",
    "problema": "Sí",
    "cambio": "Sí",
    "visible_autoservicio": "Sí"
  },
  {
    "ruta": "Soria > Caja General > Incidencia con Diferencia de poliza",
    "id_phiqus": "5d72df3a-9682-46c7-b7fc-288ddc1e2ac7",
    "incidente": "Sí",
    "solicitud": "Sí",
    "problema": "Sí",
    "cambio": "Sí",
    "visible_autoservicio": "Sí"
  },
  {
    "ruta": "Soria > Fenix_WMS > Alta usuario",
    "id_phiqus": "73a42b60-11fb-4e40-80dc-da62616b9c5a",
    "incidente": "Sí",
    "solicitud": "Sí",
    "problema": "Sí",
    "cambio": "Sí",
    "visible_autoservicio": "Sí"
  },
  {
    "ruta": "Soria > Punto de Venta > Devolucion Sin Ticket",
    "id_phiqus": "b159ab93-4a89-44bd-8c3e-3819cd3b76a7",
    "incidente": "Sí",
    "solicitud": "Sí",
    "problema": "Sí",
    "cambio": "Sí",
    "visible_autoservicio": "Sí"
  },
  {
    "ruta": "Soria > Punto de Venta > Precios",
    "id_phiqus": "4aebc159-b415-4e2e-94b5-84cba24209d2",
    "incidente": "Sí",
    "solicitud": "Sí",
    "problema": "Sí",
    "cambio": "Sí",
    "visible_autoservicio": "Sí"
  },
  {
    "ruta": "Soria > Punto de Venta > Promociones-Empate de Catálogos",
    "id_phiqus": "0c6215be-a4fb-4c49-b965-93debbffbf3d",
    "incidente": "Sí",
    "solicitud": "Sí",
    "problema": "Sí",
    "cambio": "Sí",
    "visible_autoservicio": "Sí"
  },
  {
    "ruta": "Soria > SAP > Alta de usuarios",
    "id_phiqus": "1525b540-f54a-40be-8ca3-2999ef12d777",
    "incidente": "Sí",
    "solicitud": "Sí",
    "problema": "Sí",
    "cambio": "Sí",
    "visible_autoservicio": "Sí"
  },
  {
    "ruta": "Soria > SAP > Desbloqueo&Reseteo",
    "id_phiqus": "74e6c5bc-5ee2-40f9-b00b-35ac65f5e8f7",
    "incidente": "Sí",
    "solicitud": "Sí",
    "problema": "Sí",
    "cambio": "Sí",
    "visible_autoservicio": "Sí"
  },
  {
    "ruta": "Soria > Usuarios RED > Alta usuario nnv",
    "id_phiqus": "3624adbf-0241-467f-9222-098d30382b27",
    "incidente": "Sí",
    "solicitud": "Sí",
    "problema": "Sí",
    "cambio": "Sí",
    "visible_autoservicio": "Sí"
  },
  {
    "ruta": "Soria > Usuarios RED > Desbloqueo de cuenta de red",
    "id_phiqus": "bab15e88-5b18-4025-933d-40d01129fb54",
    "incidente": "Sí",
    "solicitud": "Sí",
    "problema": "Sí",
    "cambio": "Sí",
    "visible_autoservicio": "Sí"
  },
  {
    "ruta": "Soria > Usuarios RED > Reseteo de contraseña de red",
    "id_phiqus": "1a2f93d0-f58c-492a-b91a-6ed7de459f4c",
    "incidente": "Sí",
    "solicitud": "Sí",
    "problema": "Sí",
    "cambio": "Sí",
    "visible_autoservicio": "Sí"
  },
  {
    "ruta": "Soria > Usuarios RED > Roll Estadistico",
    "id_phiqus": "6a67f875-fc44-47fe-8115-a3fbc9178a81",
    "incidente": "Sí",
    "solicitud": "Sí",
    "problema": "Sí",
    "cambio": "Sí",
    "visible_autoservicio": "Sí"
  }
];
