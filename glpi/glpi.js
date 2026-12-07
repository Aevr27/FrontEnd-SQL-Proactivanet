// glpi/glpi.js - Cargador de catalogos GLPI de prueba.
//
// Adaptado de Cargador_Catalogos_GLPI.html (Campa). La pagina arma plantillas
// y valida el Excel; simular y cargar los hace el servidor
// (handlers/glpi_catalogos.ashx, App_Code/GlpiCarga.cs), que tiene la URL y
// los tokens en Web.config y vuelve a validar todo con su propia lista
// permitida. La pagina nunca llama a GLPI directo. Por eso se quitaron del
// original la pestaña Configuracion (tokens en localStorage,
// usuario/contraseña, URL editable) y las pestañas que ejecutaban llamadas
// desde el navegador (Constructor API, Ticket guiado).
//
// Solo estan los catalogos de la lista permitida del proxy. Fuera por ahora:
// Entidades (escritura elevada, sin decidir), categorias de conocimiento (no
// existen en GLPI 12), activos personalizados y catalogo de servicios
// (experimentales) y la tabla de BI (no va a GLPI).

(function () {
  "use strict";
  var SEP = " > ";
  var HANDLER = "../handlers/glpi_catalogos.ashx";
  var MAX_FILAS = 300;   // GlpiCatalogos.MaxFilas
  var TORUS = window.TORUS || null;
  var esc = Escape.html;

  // Rutas de menu tomadas del original, escritas para GLPI 11.
  var MENU = {
    ITILCategory: "Configuración › Desplegables › Asistencia › Categorías ITIL",
    Group: "Administración › Grupos",
    Location: "Configuración › Desplegables › Común › Ubicaciones",
    RequestType: "Configuración › Desplegables › Asistencia › Orígenes de la solicitud",
    SolutionType: "Configuración › Desplegables › Asistencia › Tipos de solución",
    PendingReason: "Configuración › Desplegables › Asistencia › Motivos de espera",
    TaskCategory: "Configuración › Desplegables › Asistencia › Categorías de tareas",
    Calendar: "Configuración › Desplegables › Común › Calendarios",
    ApplianceType: "Configuración › Desplegables › Tipos › Tipos de aplicación",
    Appliance: "Activos › Aplicaciones",
    Supplier: "Gestión › Proveedores"
  };

  var ITIL_COLS = [["ruta","Ruta completa",1,"text","Dominio > Servicio TI > Clase"],["codigo","Código",0,"text","",{f:"code"}],["comentario","Comentario",0,"text","",{f:"comment"}],["incidente","Visible en incidentes",0,"bool","",{f:"is_incident"}],["solicitud","Visible en solicitudes",0,"bool","",{f:"is_request"}],["problema","Visible en problemas",0,"bool","",{f:"is_problem"}],["cambio","Visible en cambios",0,"bool","",{f:"is_change"}],["visible_autoservicio","Visible en autoservicio",0,"bool","No: el usuario ve el catálogo de servicios, no la categoría",{f:"is_helpdeskvisible"}],["grupo","Grupo técnico responsable",0,"ref","Ruta del grupo. Ej.: N2 > Redes y telecom",{f:"groups_id",ref:"Group",by:"completename"}]];
  var REQ_TYPES = [["Portal","Formularios del catálogo de servicios"],["SorIA","Bot conversacional en Teams (fase 2)"],["Teléfono N1","Llamada atendida por N1"],["Evento – Zabbix","Creado por n8n desde Zabbix (D-21)"],["Evento – Dynatrace","Creado por n8n desde Dynatrace (D-21)"],["Evento – Control-M","Creado por n8n desde Control-M (D-21)"]];

  var C = [
    { id: "soria", grp: "Para cargar", name: "Categorías SorIA (Phiqus)", itemtype: "ITILCategory", hier: "itilcategories_id", origen: "de la hoja Phiqus",
      desc: "Las 14 categorías SorIA de la hoja «Phiqus» de la Matriz de categorías, con sus niveles padre. Los padres (Soria, Soria > SAP…) van con «Visible en …» en No para que no se puedan elegir en un ticket; sólo se eligen las 14 categorías.",
      cols: ITIL_COLS.concat([["id_phiqus","ID Phiqus",0,"info","Identificador de la hoja Phiqus; solo referencia, no se envía"]]),
      rows: function () { return window.SORIA_PHIQUS || []; } },
    { id: "group", grp: "Borrador TORUS (Campa) · revisar antes", name: "Grupos resolutores", itemtype: "Group", hier: "groups_id",
      desc: "Dos niveles: padre = nivel de soporte (no recibe tickets), hijo = especialidad (recibe tickets). Precargado con los grupos candidatos TORUS.",
      cols: [["ruta","Ruta completa",1,"text","Ej.: N1.5 > POS y periféricos"],["comentario","Comentario",0,"text","",{f:"comment"}],["solicitante","Puede ser solicitante",0,"bool","",{f:"is_requester"}],["asignado","Puede ser asignado",0,"bool","Sí solo en grupos hijo",{f:"is_assign"}],["notificado","Puede ser notificado",0,"bool","",{f:"is_notify"}],["gestor","Puede ser gestor",0,"bool","",{f:"is_manager"}]],
      rows: function () { return TORUS ? TORUS.groups : []; } },
    { id: "location", grp: "Borrador TORUS (Campa) · revisar antes", name: "Ubicaciones", itemtype: "Location", hier: "locations_id",
      desc: "Árbol formato › región › sitio para enrutar por ubicación. Datos de ejemplo: sustituir por el listado real de sitios.",
      cols: [["ruta","Ruta completa",1,"text","Ej.: Tiendas > Región Norte > Tienda 0123"],["comentario","Comentario",0,"text","",{f:"comment"}],["direccion","Dirección",0,"text","",{f:"address"}],["cp","Código postal",0,"text","",{f:"postcode"}],["ciudad","Ciudad",0,"text","",{f:"town"}],["estado","Estado",0,"text","",{f:"state"}],["pais","País",0,"text","",{f:"country"}]],
      rows: [{ruta:"Tiendas",comentario:"[EJEMPLO]"},{ruta:"Tiendas > Región Norte",comentario:"[EJEMPLO]"},{ruta:"Tiendas > Región Norte > Tienda 0123",comentario:"[EJEMPLO] sustituir por catálogo real",ciudad:"Monterrey",estado:"Nuevo León",pais:"México"},{ruta:"City Club",comentario:"[EJEMPLO]"},{ruta:"CEDIS",comentario:"[EJEMPLO]"},{ruta:"OAT",comentario:"[EJEMPLO]"},{ruta:"Corporativo",comentario:"[EJEMPLO]"}] },
    { id: "itilcat", grp: "Borrador TORUS (Campa) · revisar antes", name: "Categorías ITIL (TORUS)", itemtype: "ITILCategory", hier: "itilcategories_id",
      desc: "Dominio › Servicio TI › Clase. El nivel 2 es el servicio TI. Precargado con los 40 servicios y las clases de las 98 ofertas.",
      cols: ITIL_COLS,
      rows: function () { return TORUS ? TORUS.itilcategories : []; } },
    { id: "reqtype", grp: "Borrador TORUS (Campa) · revisar antes", name: "Orígenes de la solicitud", itemtype: "RequestType",
      desc: "Cómo entró el ticket. Identifica eventos de monitoreo con «Evento – herramienta» (D-21).",
      cols: [["nombre","Nombre",1,"text",""],["comentario","Comentario",0,"text","",{f:"comment"}],["activo","Activo",0,"bool","",{f:"is_active"}],["en_tickets","Visible en tickets",0,"bool","",{f:"is_ticketheader"}],["en_seguimientos","Visible en seguimientos",0,"bool","",{f:"is_itilfollowup"}]],
      rows: REQ_TYPES.map(function (r) { return {nombre:r[0],comentario:r[1],activo:"Sí",en_tickets:"Sí",en_seguimientos:"No"}; }) },
    { id: "soltype", grp: "Borrador TORUS (Campa) · revisar antes", name: "Tipos de solución", itemtype: "SolutionType",
      desc: "Cómo se resolvió el ticket.",
      cols: [["nombre","Nombre",1,"text",""],["comentario","Comentario",0,"text","",{f:"comment"}]],
      rows: [["Resuelto por técnico","Resolución humana"],["Resuelto por automatización","Solución registrada por cuenta de servicio (n8n, SorIA)"],["Resuelto por autoservicio","El usuario resolvió con una guía o SorIA"],["Resuelto por proveedor","Solución aplicada por N4"],["Sin acción requerida","Evento que no requirió acción (KPI-15)"]].map(function (r) { return {nombre:r[0],comentario:r[1]}; }) },
    { id: "pending", grp: "Borrador TORUS (Campa) · revisar antes", name: "Motivos de espera", itemtype: "PendingReason",
      desc: "Motivos controlados para pausar el SLA y medir el tiempo de espera por causa.",
      cols: [["nombre","Nombre",1,"text",""],["comentario","Comentario",0,"text","",{f:"comment"}]],
      rows: [["Espera de usuario","Información o confirmación del usuario"],["Espera de proveedor","Caso abierto con N4"],["Espera de aprobación","Validación pendiente"],["Cambio programado","Solución depende de un cambio en ventana"]].map(function (r) { return {nombre:r[0],comentario:r[1]}; }) },
    { id: "taskcat", grp: "Borrador TORUS (Campa) · revisar antes", name: "Categorías de tareas", itemtype: "TaskCategory", hier: "taskcategories_id",
      desc: "Clasificación de tareas para medir esfuerzo por tipo de actividad.",
      cols: [["ruta","Ruta completa",1,"text",""],["comentario","Comentario",0,"text","",{f:"comment"}],["activo","Activa",0,"bool","",{f:"is_active"}]],
      rows: ["Diagnóstico","Escalamiento a proveedor","Cumplimiento de solicitud","Automatización (n8n)","Comunicación al usuario","Trabajo en campo"].map(function (n) { return {ruta:n,comentario:"",activo:"Sí"}; }) },
    { id: "calendar", grp: "Borrador TORUS (Campa) · revisar antes", name: "Calendarios", itemtype: "Calendar",
      desc: "Calendarios para el cálculo de SLA. Los horarios y días festivos se capturan después en GLPI.",
      cols: [["nombre","Nombre",1,"text",""],["comentario","Comentario",0,"text","",{f:"comment"}]],
      rows: [["CAL-01 Operación de tiendas","Horario [POR DEFINIR]"],["CAL-02 Corporativo","Horario [POR DEFINIR]"],["CAL-03 CEDIS","Horario [POR DEFINIR]"],["CAL-04 24x7","Servicios críticos e incidentes mayores"],["CAL-05 Periodos pico","Fechas [POR DEFINIR]"]].map(function (r) { return {nombre:r[0],comentario:r[1]}; }) },
    { id: "appltype", grp: "Borrador TORUS (Campa) · revisar antes", name: "Tipos de aplicación", itemtype: "ApplianceType",
      desc: "Clasificación de aplicaciones del catálogo TORUS. Cargar antes de las aplicaciones.",
      cols: [["nombre","Nombre",1,"text",""],["comentario","Comentario",0,"text","",{f:"comment"}]],
      rows: function () { return TORUS ? TORUS.appliancetypes : []; } },
    { id: "appliance", grp: "Borrador TORUS (Campa) · revisar antes", name: "Aplicaciones", itemtype: "Appliance",
      desc: "Catálogo de aplicaciones, cada una ligada a su servicio TI en el comentario. Depurar agrupadores y proveedores antes de cargar.",
      cols: [["nombre","Nombre",1,"text",""],["tipo","Tipo",0,"ref","Nombre del tipo de aplicación",{f:"appliancetypes_id",ref:"ApplianceType",by:"name"}],["comentario","Comentario",0,"text","Incluye ID TORUS y servicio TI",{f:"comment"}],["codigo","ID TORUS",0,"info","Solo referencia; no se envía"],["estado_torus","Estado en el catálogo TORUS",0,"info","Solo referencia; no se envía"]],
      rows: function () { return TORUS ? TORUS.appliances : []; } },
    { id: "supplier", grp: "Borrador TORUS (Campa) · revisar antes", name: "Proveedores", itemtype: "Supplier",
      desc: "Proveedores N4 y fabricantes. Precargado solo con los proveedores que menciona el inventario.",
      cols: [["nombre","Nombre",1,"text",""],["comentario","Comentario",0,"text","",{f:"comment"}],["correo","Correo",0,"text","",{f:"email"}],["telefono","Teléfono",0,"text","",{f:"phonenumber"}],["sitio","Sitio web",0,"text","",{f:"website"}]],
      rows: [{nombre:"Microsoft",comentario:"Azure, Microsoft 365, Entra ID"},{nombre:"Google",comentario:"Servicios de comercio digital [POR VALIDAR]"},{nombre:"GlobalSoft",comentario:"Partner de implementación y soporte N2/N3 de GLPI"}] }
  ];
  C.forEach(function (c) { c.cols = c.cols.map(function (a) { return { key: a[0], label: a[1], req: !!a[2], type: a[3], help: a[4] || "", f: a[5] && a[5].f, ref: a[5] && a[5].ref, by: a[5] && a[5].by }; }); });

  var $ = function (id) { return document.getElementById(id); };
  function norm(s) { return String(s == null ? "" : s).trim().replace(/\s+/g, " ").toLowerCase(); }
  function rowsOf(c) { return typeof c.rows === "function" ? c.rows() : (c.rows || []); }
  function boolv(v) { var n = norm(v); if (["sí","si","s","1","true","yes","x"].indexOf(n) > -1) return 1; if (["no","n","0","false",""].indexOf(n) > -1) return 0; return null; }
  function splitPath(p) { return String(p).split(SEP.trim()).map(function (x) { return x.trim(); }).filter(Boolean); }
  function joinPath(a) { return a.join(SEP); }
  function sinXlsx(destino) {
    if (typeof XLSX !== "undefined") return false;
    $(destino).innerHTML = '<div class="msg err">No cargó la librería de Excel (glpi/vendor/xlsx.mini.min.js).</div>';
    return true;
  }

  // ------------------------------------------------------------------ Menú y panel
  var cur = C[0], parsed = null, log = [], busy = false;
  function menu() {
    var html = "", g = null;
    C.forEach(function (c) {
      if (c.grp !== g) { g = c.grp; html += "<h3>" + esc(g) + "</h3>"; }
      var n = rowsOf(c).length;
      html += '<button type="button" data-c="' + c.id + '" aria-current="' + (c === cur) + '"><span>' + esc(c.name) + '</span><span class="n">' + (n || "") + "</span></button>";
    });
    $("menu").innerHTML = html;
  }
  $("menu").addEventListener("click", function (e) {
    var b = e.target.closest("button[data-c]"); if (!b) return;
    cur = C.filter(function (c) { return c.id === b.dataset.c; })[0]; parsed = null; log = []; menu(); panel();
  });

  function panel() {
    var c = cur, n = rowsOf(c).length, borrador = !c.origen;
    var cols = c.cols.map(function (k) { return "<div><b>" + esc(k.label) + "</b>" + (k.req ? " · obligatoria" : "") + (k.type === "bool" ? " · Sí/No" : "") + (k.type === "ref" ? " · nombre o ruta de un registro de " + esc(k.ref) : "") + (k.type === "info" ? " · sólo referencia, no se envía" : "") + (k.help ? '<br><span style="color:var(--muted)">' + esc(k.help) + "</span>" : "") + "</div>"; }).join("");
    $("panel").innerHTML =
      "<h2>" + esc(c.name) + "</h2>" +
      "<p>" + esc(c.desc) + "</p>" +
      (borrador ? '<div class="msg warn">Borrador de Campa (proyecto TORUS), no una lista confirmada. Revisa los datos antes de cargarlos.</div>' : "") +
      '<div class="steps">' +
      '<div class="step"><h4><span class="num">1</span>Descarga la plantilla</h4>' +
      '<div class="row"><button class="btn" type="button" id="dl">Descargar Excel' + (n ? " (" + n + " filas)" : "") + '</button><button class="btn sec" type="button" id="dl-empty">Plantilla vacía</button></div><div id="dl-msg"></div></div>' +
      '<div class="step"><h4><span class="num">2</span>Edítala en Excel (opcional)</h4><p>Agrega, quita o corrige filas. No cambies los encabezados. Los niveles de una ruta se separan con «' + esc(SEP.trim()) + "».</p></div>" +
      '<div class="step"><h4><span class="num">3</span>Súbela</h4>' +
      '<div class="drop" id="drop"><p>Arrastra aquí el Excel o <label for="file" style="color:var(--accent);text-decoration:underline;cursor:pointer">elige el archivo</label>. Se revisa antes de enviar nada.</p><input type="file" id="file" accept=".xlsx,.xls" hidden></div>' +
      '<div id="parse"></div></div>' +
      '<div class="step"><h4><span class="num">4</span>Simula y carga</h4>' +
      '<p><b>Simular</b> sólo muestra qué pasaría; no cambia nada. <b>Cargar</b> crea en GLPI lo que falte. Nunca se borra nada.</p>' +
      '<label class="chk"><input type="checkbox" id="upd"> También actualizar los que ya existen: sólo las columnas con valor en el Excel (nunca nombre, padre ni entidad). Simula primero para ver qué cambiaría.</label>' +
      '<div class="row"><button class="btn sec" type="button" id="sim" disabled>Simular</button><button class="btn" type="button" id="run" disabled>Cargar a GLPI</button><button class="btn sec" type="button" id="dl-log" disabled>Descargar resultado</button></div>' +
      '<div id="out" aria-live="polite"></div></div></div>' +
      '<details class="help tecnico"><summary>Detalles técnicos</summary>' +
      '<p class="meta"><span>Tipo en GLPI: <code>' + esc(c.itemtype) + "</code></span>" + (c.hier ? "<span>Jerárquico (padre: <code>" + c.hier + "</code>)</span>" : "") + "</p>" +
      (MENU[c.itemtype] ? '<p class="small">Dónde verlo en GLPI 11 (puede variar en 12): ' + esc(MENU[c.itemtype]) + "</p>" : "") +
      '<div class="cols">' + cols + "</div></details>";
    $("dl").onclick = function () { template(true); };
    $("dl-empty").onclick = function () { template(false); };
    var drop = $("drop");
    $("file").onchange = function (e) { if (e.target.files[0]) readFile(e.target.files[0]); e.target.value = ""; };
    drop.ondragover = function (e) { e.preventDefault(); drop.classList.add("over"); };
    drop.ondragleave = function () { drop.classList.remove("over"); };
    drop.ondrop = function (e) { e.preventDefault(); drop.classList.remove("over"); if (e.dataTransfer.files[0]) readFile(e.dataTransfer.files[0]); };
    $("sim").onclick = function () { execute(true); };
    $("run").onclick = function () { confirmar(); };
    $("dl-log").onclick = downloadLog;
  }

  // ------------------------------------------------------------------ Paso 2: plantilla
  function template(pre) {
    if (sinXlsx("dl-msg")) return;
    var c = cur, rows = pre ? rowsOf(c) : [];
    var aoa = [c.cols.map(function (k) { return k.label + (k.req ? " *" : ""); })];
    if (rows.length) rows.forEach(function (r) { aoa.push(c.cols.map(function (k) { var v = r[k.key]; return v == null ? "" : v; })); });
    else aoa.push(c.cols.map(function (k) { return k.type === "bool" ? "Sí" : (k.key === "ruta" ? "Ejemplo > Subnivel" : (k.req ? "Ejemplo" : "")); }));
    var ws = XLSX.utils.aoa_to_sheet(aoa);
    ws["!cols"] = c.cols.map(function (k) { return { wch: Math.min(60, Math.max(14, k.label.length + 4, k.key === "ruta" || k.key === "comentario" ? 45 : 0)) }; });
    ws["!autofilter"] = { ref: XLSX.utils.encode_range({ s: { r: 0, c: 0 }, e: { r: aoa.length - 1, c: c.cols.length - 1 } }) };
    var ins = [["Catálogo", c.name], ["Destino", "GLPI · itemtype " + c.itemtype], ["Generado", new Date().toLocaleString("es-MX")], ["Separador de jerarquía", SEP.trim()], [], ["Columna", "Obligatoria", "Tipo", "Campo GLPI", "Ayuda"]];
    c.cols.forEach(function (k) { ins.push([k.label, k.req ? "Sí" : "No", { text: "Texto", bool: "Sí / No", ref: "Referencia a " + k.ref + " (" + (k.by === "completename" ? "ruta completa" : "nombre") + ")", info: "Informativa: no se envía" }[k.type], k.f || (k.key === "ruta" ? "name + " + (c.hier || "") : (k.key === "nombre" ? "name" : "")), k.help]); });
    ins.push([], ["Reglas"], ["No cambies los encabezados de la hoja «Datos». Las columnas marcadas con * son obligatorias."], [c.hier ? "Ruta completa: cada nivel separado por « > ». El padre debe existir en GLPI o estar en el mismo archivo." : "Los registros se identifican por nombre: un nombre repetido actualiza el mismo registro."], ["Los valores [POR DEFINIR], [POR VALIDAR] y [EJEMPLO] deben revisarse antes de cargar a producción."]);
    var wsi = XLSX.utils.aoa_to_sheet(ins); wsi["!cols"] = [{ wch: 30 }, { wch: 12 }, { wch: 34 }, { wch: 26 }, { wch: 70 }];
    var wb = XLSX.utils.book_new(); XLSX.utils.book_append_sheet(wb, ws, "Datos"); XLSX.utils.book_append_sheet(wb, wsi, "Instrucciones");
    XLSX.writeFile(wb, "Plantilla_" + c.id + "_" + (pre && rows.length ? "precargada" : "vacia") + ".xlsx");
  }

  // ------------------------------------------------------------------ Paso 4: lectura y validación
  function readFile(f) {
    if (sinXlsx("parse")) return;
    var r = new FileReader();
    r.onload = function () {
      try {
        var wb = XLSX.read(r.result, { type: "array" });
        var ws = wb.Sheets["Datos"] || wb.Sheets[wb.SheetNames[0]];
        validate(XLSX.utils.sheet_to_json(ws, { header: 1, defval: "", raw: false }), f.name);
      } catch (e) { $("parse").innerHTML = '<div class="msg err">No se pudo leer el archivo: ' + esc(e.message) + "</div>"; }
    };
    r.readAsArrayBuffer(f);
  }
  function validate(aoa, fname) {
    var c = cur, hdr = (aoa[0] || []).map(function (h) { return norm(String(h).replace(/\s*\*$/, "")); });
    var idx = {}, missing = [];
    c.cols.forEach(function (k) { var i = hdr.indexOf(norm(k.label)); if (i < 0 && k.req) missing.push(k.label); idx[k.key] = i; });
    log = []; $("out").innerHTML = "";
    if (missing.length) { parsed = null; toggle(); $("parse").innerHTML = '<div class="msg err">Faltan columnas obligatorias: ' + esc(missing.join(", ")) + ". Usa la plantilla de este catálogo.</div>"; return; }
    var items = [], seen = {}, errs = 0;
    for (var i = 1; i < aoa.length; i++) {
      var raw = aoa[i]; if (!raw || raw.every(function (v) { return String(v).trim() === ""; })) continue;
      var it = { fila: i + 1, v: {}, err: [] };
      c.cols.forEach(function (k) {
        var v = idx[k.key] > -1 ? String(raw[idx[k.key]] == null ? "" : raw[idx[k.key]]).trim() : "";
        if (k.req && !v) it.err.push("Falta «" + k.label + "»");
        if (k.type === "bool" && v && boolv(v) === null) it.err.push("«" + k.label + "» debe ser Sí o No");
        it.v[k.key] = v;
      });
      if (c.hier) { it.path = splitPath(it.v.ruta); it.parent = joinPath(it.path.slice(0, -1)); }
      it.key = norm(c.hier ? joinPath(it.path) : it.v.nombre);
      if (it.key && seen[it.key]) it.err.push("Duplicado de la fila " + seen[it.key]); else if (it.key) seen[it.key] = it.fila;
      items.push(it);
    }
    // Un padre que no viene en el archivo puede existir ya en GLPI; eso se
    // sabrá al simular contra GLPI, así que aquí sólo se avisa.
    if (c.hier) items.forEach(function (it) { if (it.parent && !seen[norm(it.parent)]) it.aviso = "El padre «" + it.parent + "» no está en el archivo: debe existir ya en GLPI"; });
    items.forEach(function (it) { if (it.err.length) errs++; });
    if (c.hier) items.sort(function (a, b) { return (a.path || []).length - (b.path || []).length; });
    parsed = { file: fname, items: items, errs: errs };
    $("parse").innerHTML = '<div class="msg ' + (errs ? "warn" : "ok") + '">' + esc(fname) + ": " + items.length + " filas leídas, " + errs + " con errores." + (errs ? " Las filas con error se omitirían al cargar." : "") + "</div>" + previewTable(items);
    toggle();
  }
  function previewTable(items) {
    var cols = cur.cols.filter(function (k) { return k.type !== "info"; }), shown = items.slice(0, 200);
    return '<div class="tbl"><table><thead><tr><th>Fila</th><th>Estado</th>' + cols.map(function (k) { return "<th>" + esc(k.label) + "</th>"; }).join("") + "</tr></thead><tbody>" +
      shown.map(function (it) {
        var st = it.err.length ? ["s-err", it.err.join("; ")] : (it.aviso ? ["s-warn", it.aviso] : ["s-ok", "Válida"]);
        return "<tr><td>" + it.fila + '</td><td class="st ' + st[0] + '">' + esc(st[1]) + "</td>" + cols.map(function (k) { return "<td>" + esc(it.v[k.key]) + "</td>"; }).join("") + "</tr>";
      }).join("") +
      "</tbody></table></div>" + (items.length > 200 ? '<p class="meta">Se muestran las primeras 200 filas.</p>' : "");
  }

  // ------------------------------------------------------------------ Paso 4: simulación y carga (en el servidor)
  function toggle() {
    var ok = !!(parsed && parsed.items.some(function (it) { return !it.err.length; })) && !busy;
    $("sim").disabled = !ok; $("run").disabled = !ok; $("dl-log").disabled = !log.length || busy;
  }

  // Sólo viajan las filas sin error; el servidor las vuelve a validar. Los
  // Sí/No van como 0/1 y las referencias como texto (el servidor busca el ID).
  function payload() {
    var c = cur;
    return { catalogo: c.itemtype, actualizar: $("upd").checked, filas: parsed.items.filter(function (it) { return !it.err.length; }).map(function (it) {
      var campos = {};
      c.cols.forEach(function (k) {
        var v = it.v[k.key];
        if (!k.f || v === "") return;
        campos[k.f] = k.type === "bool" ? boolv(v) : v;
      });
      var f = { fila: it.fila, campos: campos };
      if (c.hier) f.ruta = it.v.ruta; else f.nombre = it.v.nombre;
      return f;
    }) };
  }

  function llamar(accion, cuerpo) {
    return fetch(HANDLER + "?accion=" + accion, { method: "POST", credentials: "same-origin",
      headers: { "Content-Type": "application/json" }, body: JSON.stringify(cuerpo || {}) })
      .catch(function () { throw new Error("No se pudo contactar al servidor del tablero."); })
      .then(function (r) {
        return r.text().then(function (t) {
          var j = null; try { j = JSON.parse(t); } catch (e) {}
          if (!r.ok) throw new Error((j && j.error) || ("HTTP " + r.status));
          return j;
        });
      });
  }

  function confirmar() {
    var n = payload().filas.length, upd = $("upd").checked;
    $("out").innerHTML = '<div class="msg warn">Vas a crear en GLPI los registros que no existan de «' + esc(cur.name) + "» (" + n + " filas válidas)" + (upd ? " y a <b>actualizar los que ya existen</b> con las columnas del Excel" : "") + '. <button class="btn danger" type="button" id="confirm">Confirmar carga</button> <button class="btn sec" type="button" id="cancel">Cancelar</button></div>';
    $("confirm").onclick = function () { execute(false); };
    $("cancel").onclick = function () { $("out").innerHTML = ""; };
  }

  function execute(dry) {
    if (busy || !parsed) return;
    var body = payload();
    if (body.filas.length > MAX_FILAS) { $("out").innerHTML = '<div class="msg err">Máximo ' + MAX_FILAS + " filas por carga; divide el archivo (padres primero).</div>"; return; }
    busy = true; log = []; toggle();
    $("out").innerHTML = '<div class="msg info">' + (dry ? "Simulando (solo lectura)…" : "Cargando…") + "</div>";
    llamar(dry ? "simular" : "cargar", body).then(function (r) {
      var omitidas = parsed.items.filter(function (it) { return it.err.length; }).map(function (it) {
        return { fila: it.fila, registro: it.v.ruta || it.v.nombre || "", accion: "Omitida", id: "", detalle: it.err.join("; ") };
      });
      log = omitidas.concat(r.resultado || []).sort(function (a, b) { return a.fila - b.fila; });
      var cnt = {}; log.forEach(function (l) { cnt[l.accion] = (cnt[l.accion] || 0) + 1; });
      $("out").innerHTML = '<div class="msg ' + (cnt.Error || cnt["No procesada"] ? "warn" : "ok") + '">' + (dry ? "Simulación terminada. No se escribió nada en GLPI." : "Carga terminada.") + "</div>" +
        '<div class="summary">' + Object.keys(cnt).map(function (k) { return "<span>" + esc(k) + ": " + cnt[k] + "</span>"; }).join("") + "</div>" + logTable();
    }).catch(function (e) {
      $("out").innerHTML = '<div class="msg err">' + esc(e.message) + "</div>";
    }).then(function () { busy = false; toggle(); });
  }

  function logTable() {
    var cls = { "Creada": "s-ok", "Actualizada": "s-ok", "Se crearía": "s-info", "Se actualizaría": "s-info", "Sin cambio": "", "Omitida": "s-warn", "Error": "s-err", "No procesada": "s-err" };
    return '<div class="tbl"><table><thead><tr><th>Fila</th><th>Registro</th><th>Acción</th><th>ID GLPI</th><th>Detalle</th></tr></thead><tbody>' +
      log.map(function (l) { return "<tr><td>" + esc(l.fila) + "</td><td>" + esc(l.registro) + '</td><td class="st ' + (cls[l.accion] || "") + '">' + esc(l.accion) + "</td><td>" + esc(l.id) + "</td><td>" + esc(l.detalle) + "</td></tr>"; }).join("") + "</tbody></table></div>";
  }

  function downloadLog() {
    if (sinXlsx("out") || !log.length) return;
    var ws = XLSX.utils.json_to_sheet(log.map(function (l) { return { Fila: l.fila, Registro: l.registro, "Acción": l.accion, "ID GLPI": l.id == null ? "" : l.id, Detalle: l.detalle }; }));
    ws["!cols"] = [{ wch: 6 }, { wch: 60 }, { wch: 16 }, { wch: 10 }, { wch: 80 }];
    var wb = XLSX.utils.book_new(); XLSX.utils.book_append_sheet(wb, ws, "Resultado");
    XLSX.writeFile(wb, "Resultado_" + cur.id + "_" + new Date().toISOString().slice(0, 16).replace(/[:T]/g, "-") + ".xlsx");
  }

  // ------------------------------------------------------------------ Conexión
  function setConn(cls, t) { var c = $("conn"); c.textContent = t; c.className = "conn" + (cls ? " " + cls : ""); }
  function estado() {
    fetch(HANDLER, { credentials: "same-origin" }).then(function (r) { return r.ok ? r.json() : null; }).then(function (e) {
      if (!e) { setConn("bad", "Sin servidor del cargador"); return; }
      if (!e.token_usuario) { setConn("bad", "Falta el token de usuario en el servidor"); return; }
      setConn("", "GLPI configurado (sin probar)");
    }).catch(function () { setConn("bad", "Sin servidor del cargador"); });
  }
  $("probar").addEventListener("click", function () {
    setConn("", "Probando…");
    llamar("probar").then(function (s) {
      setConn("ok", "Conectado como " + (s.usuario || "?") + " · " + (s.perfil || "sin perfil") + " · " + (s.entidad || "entidad " + s.entidad_id));
    }).catch(function (e) { setConn("bad", e.message); });
  });

  // ------------------------------------------------------------------ Pestañas
  var TABS = { "tab-cat": "view-cat", "tab-help": "view-help" };
  Object.keys(TABS).forEach(function (t) {
    $(t).addEventListener("click", function () {
      Object.keys(TABS).forEach(function (o) { $(o).setAttribute("aria-selected", o === t); $(TABS[o]).hidden = o !== t; });
    });
  });
  menu(); panel(); estado();
  if (!TORUS) $("panel").insertAdjacentHTML("afterbegin", '<div class="msg warn">No se cargaron los datos TORUS (glpi/datos-torus.js); esas plantillas saldrán vacías.</div>');
})();
