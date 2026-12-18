package ai.twolab.teum

import org.json.JSONObject
import java.time.LocalDate

// Avoid JNI modified UTF-8. Passing UTF-8 bytes also preserves embedded NUL in notes.
internal object Native {
    init { System.loadLibrary("teum") }
    external fun crypt(encrypt:Boolean,key:ByteArray,data:ByteArray):ByteArray?
    external fun invoke(payload:ByteArray):ByteArray
    external fun count(text:ByteArray):Int
    external fun visible(n:Int,attached:Boolean,deleted:Boolean):Boolean
    external fun slot(hour:Int,minute:Int,width:Int):Int
    external fun intensity(n:Int):Int
    external fun alarmValid(hour:Int,minute:Int,mask:Int):Boolean
    external fun evening(hour:Int):Boolean
    external fun weekday(day:Int,first:Int):Int
    external fun expired(stamp:Double,now:Double):Boolean
    external fun days(today:Int,target:Int):Int
    external fun streak(days:IntArray,today:Int):IntArray
    external fun join(a:Int,b:Int,limit:Int,gap:Double,maxGap:Double,sameDay:Boolean,media:Boolean):Boolean
    external fun matches(stamp:Long,from:Long,to:Long,count:Int,min:Int,max:Int,weekday:Int,mask:Int):Boolean
    external fun contains(text:ByteArray,query:ByteArray):Boolean
}

data class Stats(val current:Int,val longest:Int,val next:Int?,val progress:Double)

object Core {
    fun call(op:String,vararg fields:Pair<String,Any?>):JSONObject {
        val request=JSONObject()
        for ((key,value) in fields) request.put(key,value)
        val result=JSONObject(String(Native.invoke(request.put("op",op).toString().toByteArray()),Charsets.UTF_8))
        if (result.has("error")) throw IllegalArgumentException(result.getString("error"))
        return result
    }
    fun slot(hour:Int,minute:Int,width:Int=15)=Native.slot(hour,minute,width)
    fun count(text:String)=Native.count(text.toByteArray())
    fun visible(chars:Int,attached:Boolean,deleted:Boolean)=Native.visible(chars,attached,deleted)
    fun intensity(chars:Int)=Native.intensity(chars)
    fun expired(stamp:Long,now:Long)=Native.expired(stamp/1000.0,now/1000.0)
    fun weekday(weekday:Int,first:Int)=Native.weekday(weekday,first)
    fun alarmValid(hour:Int,minute:Int,mask:Int)=Native.alarmValid(hour,minute,mask)
    fun evening(hour:Int)=Native.evening(hour)
    fun dday(day:LocalDate,today:LocalDate=LocalDate.now()):String {
        val n=Native.days(today.toEpochDay().toInt(),day.toEpochDay().toInt())
        return when { n>0 -> "D-$n"; n<0 -> "D+${-n.toLong()}"; else -> "D-Day" }
    }
    fun streak(notes:List<Note>,today:LocalDate=LocalDate.now()):Stats {
        val ds=notes.filter { it.visible }.map { it.day.toEpochDay().toInt() }.toIntArray()
        val stats=Native.streak(ds,today.toEpochDay().toInt())
        return Stats(stats[0],stats[1],stats[2].takeIf { it>0 },if (stats[2]==0) 1.0 else
            (stats[0]-stats[3]).toDouble()/(stats[2]-stats[3]))
    }
    fun search(notes:List<Note>,query:String):List<Note> {
        fun bytes(s:String)=java.text.Normalizer.normalize(s,java.text.Normalizer.Form.NFC).toByteArray()
        val q=bytes(query)
        return if (q.isEmpty()) notes else notes.filter { Native.contains(bytes(it.text),q) }
    }
    fun matches(note:Note,start:Long?,end:Long?,min:Int?,max:Int?,weekdays:List<Int>):Boolean {
        val mask=weekdays.fold(0) { bits,d -> bits or (1 shl (d-1)) }
        return Native.matches(note.date,start?:Long.MIN_VALUE,end?:Long.MAX_VALUE,note.charCount,
            min?:0,max?:Int.MAX_VALUE,note.day.dayOfWeek.value,mask)
    }
    fun groups(notes:List<Note>,limit:Int,gapMinutes:Int):List<List<Note>> {
        val groups=mutableListOf<MutableList<Note>>()
        for (n in notes) {
            val p=groups.lastOrNull()?.last()
            if (p!=null && Native.join(p.charCount,n.charCount,limit,
                (p.date.toDouble()-n.date)/1000.0,gapMinutes*60.0,p.day==n.day,
                p.attachments.isNotEmpty() || n.attachments.isNotEmpty())) groups.last().add(n)
            else groups.add(mutableListOf(n))
        }
        return groups
    }
}
