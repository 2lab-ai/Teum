package ai.twolab.teum

import java.io.File
import java.time.LocalDate
import java.util.Base64

// Ends at the actual Kotlin ↔ JNI boundary. Does not use Android framework stubs.
fun main(args:Array<String>) {
    val linkedId = "6F9619FF-8B86-D011-B42D-00C04FC964FF"
    check(CalendarEvent.url(linkedId.lowercase()) == "teum://note?id=$linkedId")
    check(CalendarEvent.noteId(null) == null && CalendarEvent.noteId("1-1-1-1-1") == null)
    check(CalendarEvent.start(20, 10) == 20L && CalendarEvent.start(10, 20) == 20L + CalendarEvent.DURATION)
    val folder=File(args.single())
    val seed=File(folder,"words").readText()
    check(seed.split(" ").size==20)
    fun invoke(request:String)=String(Native.invoke(request.toByteArray()),Charsets.UTF_8)
    val result=invoke("""{"op":"backup.derive","seed":"$seed"}""")
    val raw=result.substringAfter("\"key\":\"").substringBefore('"')
    val key=Base64.getDecoder().decode(raw)
    val plain=File(folder,"plain").readBytes()
    val input=File(folder,"swift.enc").readBytes()
    check(Native.crypt(false,key,input)!!.contentEquals(plain))
    val sealed=Native.crypt(true,key,plain)!!
    check(!sealed.contentEquals(input))
    File(folder,"kotlin.enc").writeBytes(sealed)
    check(Native.crypt(false,ByteArray(32),sealed)==null)
    check(Native.crypt(false,key,ByteArray(59))==null)
    check(Native.crypt(true,ByteArray(1),plain)==null)
    sealed[0]=(sealed[0].toInt() xor 1).toByte()
    check(Native.crypt(false,key,sealed)==null)
    check(Native.crypt(false,key,Native.crypt(true,key,byteArrayOf())!!)!!.isEmpty())
    val large=ByteArray(1024*1024+1) { it.toByte() }
    check(Native.crypt(false,key,Native.crypt(true,key,large)!!)!!.contentEquals(large))
    check(invoke("[").contains("error"))
    check(Core.slot(14,30)==58 && Core.slot(23,59)==95)
    check(Core.weekday(1,2)==6)
    check(Core.count(" \n👩🏽‍💻가e\u0301 ")==3 && Core.count("a\u0000b")==3)
    check(Core.visible(0,true,false) && !Core.visible(5,false,true))
    check(listOf(0,50,51,150,151).map(Core::intensity)==listOf(0,1,2,2,3))
    check(!Core.expired(0,2592000000) && Core.expired(0,2592000001))
    val day=LocalDate.of(2026,3,1)
    check(Core.dday(day,day)=="D-Day" && Core.dday(day.plusDays(1),day)=="D-1")
    check(!Core.evening(14) && Core.evening(15) && Core.alarmValid(23,59,127) && !Core.alarmValid(24,0,1))
    val stamp=day.atTime(12,0).atZone(java.time.ZoneId.systemDefault()).toInstant().toEpochMilli()
    val a=Note(date=stamp,text="TEUM 가")
    val b=Note(date=stamp+1800000,text="두 번째")
    val notes=listOf(b,a)
    check(Core.matches(a,stamp,stamp,6,6,listOf(7)))
    check(Core.groups(notes,6,30).size==1 && Core.groups(notes,6,29).size==2)
    check(Core.search(notes,"teum 가")==listOf(a))
    check(Core.streak(notes,day.plusDays(1)).current==1)
    check(Core.streak(notes,day.plusDays(2)).current==0)
    check(Core.streak(emptyList(),day).next==7)
    val days=(0..6).map { a.copy(date=day.minusDays(it.toLong()).atStartOfDay(java.time.ZoneId.systemDefault()).toInstant().toEpochMilli()) }
    check(Core.streak(days,day)==Stats(7,7,30,0.0))
    println("PASS Kotlin domain, emoji, C ABI, JNI exchange and tamper checks")
}
