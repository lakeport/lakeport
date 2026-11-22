package dev.lakeport.runtime;
import java.util.*;
import java.nio.charset.StandardCharsets;
/** Fresh Lean Raw frames go through canonical C; op frames receive a real Reply header. */
final class Schema3GoldenSuite {
 @SuppressWarnings("unchecked")
 static TestSupport run(String file){
  TestSupport t=new TestSupport("fresh-schema3-lean-goldens");int rows=0;
  for(String line:new String(TestSupport.read(file),StandardCharsets.UTF_8).split("\n")){
   if(line.isEmpty())continue;Map<String,Object> row=(Map<String,Object>)TestSupport.parseJson(line);
   List<Object> values=(List<Object>)row.get("bytes");byte[] bytes=new byte[values.size()];for(int i=0;i<bytes.length;i++)bytes[i]=(byte)((Number)values.get(i)).intValue();
   String name=(String)row.get("name");Wire2.RawFrame raw=Wire2.decodeRawFrame(bytes);
   t.eq(name+" schema",3L,raw.schemaVersion);try {t.check(name+" canonical bytes",Arrays.equals(bytes,Wire2.encodeRawFrame(3,raw.records)));}catch(IllegalArgumentException ex){t.check(name+" canonical reencode: "+ex.getMessage(),false);}
   if(!name.startsWith("event-")){
    List<Wire2.RawRecord> records=new ArrayList<>();records.add(new Wire2.RawRecord(Wire2.TAG_HEADER,new long[]{1,0,42,1,1,1,1,1,1,0,1,1,0,0,0,0,1,0},new String[0]));
    byte[] header=Wire2.encodeRawFrame(3,records);byte[] full=Arrays.copyOf(header,header.length+bytes.length-16);System.arraycopy(bytes,16,full,header.length,bytes.length-16);java.nio.ByteBuffer.wrap(full).order(java.nio.ByteOrder.LITTLE_ENDIAN).putInt(12,1+raw.records.size());
    Wire2.Message reply=Wire2.decodeReply2(full);t.check(name+" complete DTO",reply.ops.size()==1 && reply.ops.get(0).element.length==10);
   }
   rows++;
  }
  t.eq("fresh corpus rows",65,rows);return t;
 }
}
