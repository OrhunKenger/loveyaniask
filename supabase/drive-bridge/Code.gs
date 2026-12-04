/**
 * Loveyaniask Drive köprüsü (Google Apps Script web uygulaması).
 *
 * Fotoğrafları Orhun'un Drive'ına, "Loveyaniask" klasörünün altına kaydeder.
 * Sadece Supabase Edge Function çağırır; her istekte gizli anahtar kontrol edilir.
 *
 * Kurulum (bir kez):
 *   1) script.new → bu dosyanın içeriğini yapıştır.
 *   2) Project Settings → Script Properties → BRIDGE_SECRET = (gizli anahtar).
 *      Anahtar repoda YOK; Supabase'de DRIVE_BRIDGE_SECRET olarak da durur.
 *   3) Deploy → New deployment → Web app
 *        Execute as: Me   ·   Who has access: Anyone
 *      → izin ver, çıkan /exec URL'sini Supabase'e DRIVE_BRIDGE_URL olarak koy.
 *
 * İstek (POST, JSON):
 *   { secret, action: "upload", folder: "mood"|"places"|"profiles", name, mimeType, data(base64) }
 *     → { ok: true, id }
 *   { secret, action: "get", id }     → { ok: true, mimeType, data(base64) }
 *   { secret, action: "delete", id }  → { ok: true }   (çöp kutusuna atar)
 */

var ROOT_NAME = 'Loveyaniask';
var FOLDERS = ['mood', 'places', 'profiles'];

function doPost(e) {
  try {
    var req = JSON.parse(e.postData.contents);
    var secret = PropertiesService.getScriptProperties().getProperty('BRIDGE_SECRET');
    if (!secret || req.secret !== secret) return reply_({ ok: false, error: 'auth' });

    switch (req.action) {
      case 'upload': return reply_(upload_(req));
      case 'get':    return reply_(get_(req));
      case 'delete': return reply_(remove_(req));
      default:       return reply_({ ok: false, error: 'action' });
    }
  } catch (err) {
    return reply_({ ok: false, error: String(err) });
  }
}

function upload_(req) {
  if (FOLDERS.indexOf(req.folder) < 0) return { ok: false, error: 'folder' };
  if (!req.name || !req.data) return { ok: false, error: 'params' };
  var bytes = Utilities.base64Decode(req.data);
  var blob = Utilities.newBlob(bytes, req.mimeType || 'image/jpeg', req.name);
  var file = folder_(req.folder).createFile(blob);
  return { ok: true, id: file.getId() };
}

function get_(req) {
  var file = ownFile_(req.id);
  if (!file) return { ok: false, error: 'not_found' };
  var blob = file.getBlob();
  return { ok: true, mimeType: blob.getContentType(), data: Utilities.base64Encode(blob.getBytes()) };
}

function remove_(req) {
  var file = ownFile_(req.id);
  if (!file) return { ok: false, error: 'not_found' };
  file.setTrashed(true);
  return { ok: true };
}

/** Sadece Loveyaniask klasörlerindeki dosyalara izin ver (başka Drive dosyasına erişilemesin). */
function ownFile_(id) {
  if (!id) return null;
  var file;
  try { file = DriveApp.getFileById(id); } catch (err) { return null; }
  if (file.isTrashed()) return null;
  var allowed = {};
  FOLDERS.forEach(function (name) { allowed[folder_(name).getId()] = true; });
  var parents = file.getParents();
  while (parents.hasNext()) {
    if (allowed[parents.next().getId()]) return file;
  }
  return null;
}

function folder_(name) {
  var props = PropertiesService.getScriptProperties();
  var key = 'FOLDER_' + name;
  var id = props.getProperty(key);
  if (id) {
    try { return DriveApp.getFolderById(id); } catch (err) { /* silinmiş, yeniden oluştur */ }
  }
  var root = root_();
  var it = root.getFoldersByName(name);
  var folder = it.hasNext() ? it.next() : root.createFolder(name);
  props.setProperty(key, folder.getId());
  return folder;
}

function root_() {
  var props = PropertiesService.getScriptProperties();
  var id = props.getProperty('ROOT_FOLDER');
  if (id) {
    try { return DriveApp.getFolderById(id); } catch (err) { /* yeniden oluştur */ }
  }
  var it = DriveApp.getFoldersByName(ROOT_NAME);
  var root = it.hasNext() ? it.next() : DriveApp.createFolder(ROOT_NAME);
  props.setProperty('ROOT_FOLDER', root.getId());
  return root;
}

function reply_(obj) {
  return ContentService.createTextOutput(JSON.stringify(obj)).setMimeType(ContentService.MimeType.JSON);
}

/** Editörden bir kez çalıştır: Drive izni ister ve klasörleri oluşturur. */
function setup() {
  FOLDERS.forEach(folder_);
  Logger.log('Hazır: ' + root_().getUrl());
}
