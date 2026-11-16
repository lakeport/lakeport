import LakeportXml.Types
import LakeportXml.Swar
import LakeportXml.Monoid
import LakeportXml.Serializer
import LakeportXml.Parser
import LakeportXml.Tape
import LakeportXml.Stream
import LakeportXml.Codec
import LakeportXml.Laws
/-!
# `LakeportXml` — Verified Parallel SWAR/Monoid XML 1.0 + Namespaces SDK for Lakeport

Umbrella module re-exporting:
- `LakeportXml.Types` (`XmlName`, `XmlAttr`, `XmlProlog`, `XmlNode`, `XmlDocument`, `XmlError`, `Xml`)
- `LakeportXml.Swar` (64-bit `UInt64` word-at-a-time SWAR scanners & UTF-8 validator)
- `LakeportXml.Monoid` (`XmlLexState`, `XmlLexTrans`, `TagStackSummary`, parallel `Task.spawn` scan)
- `LakeportXml.Serializer` (`Xml.stringify`, `Xml.render`, `Xml.pretty`, `Xml.toUTF8`)
- `LakeportXml.Parser` (`Xml.parse`, `Xml.parseNode`, `Xml.parseBytes`, strict DTD/XXE rejection)
- `LakeportXml.Tape` (`XmlTape`, `XmlTape.index`, `XmlTape.indexParallel`, `XmlCursor`)
- `LakeportXml.Stream` (`XmlStream`, `pushBytes`, `push`, `finish`)
- `LakeportXml.Codec` (`ToXml`, `FromXml`, `ToXmlAttr`, `FromXmlAttr`, `XmlCodec`, `LawfulXmlCodec`,
  `toXml`, `fromXml`, `encodeXml`, `decodeXml`, `encodeXmlBytes`, `decodeXmlBytes`)
- `LakeportXml.Laws` (kernel-verified monoid, stack, escape, codec, and XXE rejection theorems)
-/
