package ai.twolab.teum

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.os.Handler
import android.os.Looper
import android.widget.Toast
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.UUID

fun uuid() = UUID.randomUUID().toString().uppercase()
private fun Long.localDay() = Instant.ofEpochMilli(this).atZone(ZoneId.systemDefault()).toLocalDate()
private fun JSONObject.nullableString(key:String) = if (isNull(key)) null else getString(key)
private fun verifiedId(id:String):String = UUID.fromString(id).toString().uppercase()

data class Attachment(
    val id:String=uuid(), val kind:String, val fileName:String, val duration:Double=0.0,
    val transcription:String?=null, val mime:String="", val createdAt:Long=System.currentTimeMillis(),
    val textOverlay:String?=null
) {
    init {
        verifiedId(id)
        require(kind in setOf("image","video","audio"))
        require(fileName.isNotBlank() && fileName !in setOf(".","..") && fileName.none { it=='/' || it=='\\' || it=='\u0000' })
    }
    fun json():JSONObject = JSONObject().put("id",id).put("kind",kind).put("fileName",fileName)
        .put("duration",duration).put("transcription",transcription).put("mime",mime).put("createdAt",createdAt).put("textOverlay",textOverlay)
    companion object {
        fun parse(o:JSONObject) = Attachment(verifiedId(o.getString("id")),o.getString("kind"),o.getString("fileName"),
            o.getDouble("duration"),o.nullableString("transcription"),o.getString("mime"),o.getLong("createdAt"),o.nullableString("textOverlay"))
    }
}

data class Note(
    val id:String=uuid(), val date:Long=System.currentTimeMillis(), val text:String="",
    val attachments:List<Attachment> = emptyList(), val deletedAt:Long?=null, val transcriptionStatus:String?=null
) {
    val day:LocalDate get()=date.localDay()
    val charCount:Int by lazy { Core.count(text) }
    val visible:Boolean get()=Core.visible(charCount,attachments.isNotEmpty(),deletedAt!=null)
    fun json():JSONObject = JSONObject().put("id",id).put("date",date).put("text",text)
        .put("attachments",JSONArray(attachments.map { it.json() })).put("deletedAt",deletedAt).put("transcriptionStatus",transcriptionStatus)
    companion object {
        fun parse(json:JSONObject):Note {
            val array=json.getJSONArray("attachments")
            return Note(verifiedId(json.getString("id")),json.getLong("date"),json.getString("text"),
                List(array.length()){Attachment.parse(array.getJSONObject(it))},
                if (json.isNull("deletedAt")) null else json.getLong("deletedAt"),json.nullableString("transcriptionStatus"))
        }
    }
}

data class DDay(val id:String=uuid(), val title:String, val date:Long, val color:String?=null) {
    val day:LocalDate get()=date.localDay()
    val label:String get()=Core.dday(day)
}

private class Journal(context:Context):SQLiteOpenHelper(context,"teum.db",null,1) {
    override fun onCreate(db:SQLiteDatabase) {
        db.execSQL("CREATE TABLE notes (id TEXT PRIMARY KEY, stamp INTEGER NOT NULL, body TEXT NOT NULL)")
        db.execSQL("CREATE INDEX note_dates ON notes(stamp DESC)")
        db.execSQL("CREATE TABLE ddays (id TEXT PRIMARY KEY,title TEXT NOT NULL,stamp INTEGER NOT NULL,color TEXT)")
    }
    override fun onUpgrade(db:SQLiteDatabase, oldVersion:Int, newVersion:Int) = error("지원하지 않는 데이터베이스")
}

class Store(context:Context) {
    private val app=context.applicationContext
    val prefs=app.getSharedPreferences("teum",Context.MODE_PRIVATE)
    val attachmentsDir:File get()=File(app.filesDir,"attachments").apply { mkdirs() }
    companion object { private var journal:Journal?=null }
    private val sql=synchronized(Store::class.java) { journal ?: Journal(app).also { journal=it } }
    private fun warn(message:String) {
        Handler(Looper.getMainLooper()).post { Toast.makeText(app,message,Toast.LENGTH_LONG).show() }
    }
    private fun <T> read(query:()->List<T>):List<T> = try { query() } catch (_:Exception) {
        warn("기록을 읽을 수 없습니다. 기기의 원본은 유지됩니다.")
        emptyList()
    }
    private fun write(notify:Boolean=true,block:(SQLiteDatabase)->Unit):Boolean {
        try {
            val db=sql.writableDatabase
            db.beginTransaction()
            try { block(db); db.setTransactionSuccessful() } finally { db.endTransaction() }
        } catch (_:Exception) {
            warn("변경 사항을 저장하지 못했습니다.")
            return false
        }
        runCatching { Widgets.refresh(app) }
        if (notify) runCatching { Transfer.changed(app) }
        return true
    }
    fun readAllStrict():List<Note> = sql.readableDatabase.rawQuery("SELECT body FROM notes ORDER BY stamp DESC,rowid DESC",null).use { c ->
        buildList { while (c.moveToNext()) add(Note.parse(JSONObject(c.getString(0)))) }
    }
    fun notes()=read { readAllStrict() }
    fun visible()=notes().filter { it.visible }
    private fun find(db:SQLiteDatabase,id:String):Note? = db.rawQuery("SELECT body FROM notes WHERE id=?",arrayOf(verifiedId(id))).use {
        if (it.moveToFirst()) Note.parse(JSONObject(it.getString(0))) else null
    }
    private fun put(db:SQLiteDatabase,note:Note,conflict:String="REPLACE") {
        val key=verifiedId(note.id)
        db.execSQL("INSERT OR $conflict INTO notes VALUES(?,?,?)",arrayOf<Any?>(key,note.date,note.json().toString()))
    }
    fun save(note:Note,expected:Note?=null)=write { db ->
        val old=find(db,note.id)
        require(expected==null || old==expected)
        require(old?.deletedAt==null || note.deletedAt!=null)
        put(db,note)
    }
    fun delete(id:String)=write { db ->
        val note=requireNotNull(find(db,id))
        put(db,note.copy(deletedAt=System.currentTimeMillis()))
    }
    fun restore(id:String)=write { db -> put(db,requireNotNull(find(db,id)).copy(deletedAt=null)) }
    private fun remove(ids:Set<String>):Boolean {
        if (ids.isEmpty()) return true
        val removed=mutableListOf<Attachment>()
        val ok=write { db ->
            for (id in ids) {
                val note=requireNotNull(find(db,id))
                require(note.deletedAt!=null)
                removed.addAll(note.attachments)
                db.delete("notes","id=?",arrayOf(verifiedId(id)))
            }
            val retained=readAllStrict().flatMap { it.attachments }.map { it.fileName }.toSet()
            removed.removeAll { it.fileName in retained }
        }
        if (ok) removed.forEach { runCatching { Media.delete(app,it) } }
        return ok
    }
    fun purge(id:String)=remove(setOf(id))
    fun purgeAll(ids:Set<String>)=remove(ids)
    fun clean():Int {
        val now=System.currentTimeMillis()
        val ids=notes().filter { it.deletedAt?.let { stamp -> Core.expired(stamp,now) }==true }.map { it.id }.toSet()
        return if (remove(ids)) ids.size else 0
    }
    fun replaceAll(notes:List<Note>,expected:List<Note>?=null)=write(false) { db ->
        require(expected==null || expected==readAllStrict())
        require(notes.isNotEmpty())
        db.delete("notes",null,null)
        notes.forEach { put(db,it,"ABORT") }
    }
    fun merge(notes:List<Note>)=write { db -> notes.forEach { put(db,it,"IGNORE") } }
    fun ddays():List<DDay> = read {
        sql.readableDatabase.rawQuery("SELECT id,title,stamp,color FROM ddays ORDER BY stamp,id",null).use { c ->
            buildList { while (c.moveToNext()) add(DDay(c.getString(0),c.getString(1),c.getLong(2),c.getString(3))) }
        }
    }
    fun save(day:DDay)=write(false) { db ->
        require(day.title.isNotBlank())
        db.execSQL("INSERT OR REPLACE INTO ddays VALUES(?,?,?,?)",arrayOf<Any?>(verifiedId(day.id),day.title,day.date,day.color))
    }
    fun deleteDay(id:String)=write(false) { db -> db.delete("ddays","id=?",arrayOf(verifiedId(id))) }
}
