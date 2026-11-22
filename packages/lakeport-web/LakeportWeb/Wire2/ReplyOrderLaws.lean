import LakeportWeb.Wire2.HeaderLaws
import LakeportWeb.Wire2.RecordLaws
import LakeportWeb.Wire2.MetadataRecordLaws
import LakeportWeb.Wire2.CodecSupport
namespace Lakeport.Web.Wire2.Reply2.Structural
open Wire.Raw

theorem readOps_prefix (ops : List Op) (tail : List Record)
    (stop : readOps tail = .ok ([],tail)) :
    readOps (ops.map opRecord ++ tail) = .ok (ops,tail) := by
  induction ops with
  | nil => exact stop
  | cons op ops ih => simp [List.map_cons,readOps,op_tag,op_roundtrip,ih,bind,Except.bind]

theorem readOps_exact (records : List Record) (ops : List Op) (tail : List Record)
    (done : readOps records = .ok (ops,tail)) : records = ops.map opRecord ++ tail := by
  induction records generalizing ops tail with
  | nil => cases done; rfl
  | cons record records ih =>
    simp only [readOps] at done
    split at done
    · split at done
      · rename_i op parsed
        obtain ⟨pair,recursive,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp done
        rcases pair with ⟨restOps,restTail⟩
        change Except.ok (op::restOps,restTail) = .ok (ops,tail) at finished
        cases finished
        rw [List.map_cons,List.cons_append,op_exact record op parsed,ih restOps tail recursive]
      · contradiction
    · cases done; rfl

theorem readPresented_prefix (images : List Presented) (rows tail : List Record)
    (encoded : images.mapM presentedRecord = .ok rows)
    (stop : readPresented tail = .ok ([],tail)) :
    readPresented (rows ++ tail) = .ok (images,tail) := by
  induction images generalizing rows with
  | nil => change Except.ok [] = .ok rows at encoded; cases encoded; exact stop
  | cons image images ih =>
      simp only [List.mapM_cons] at encoded
      obtain ⟨record,first,more⟩ := (DataCodec.except_bind_ok _ _ _).mp encoded
      obtain ⟨records,rest,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
      change Except.ok (record::records) = .ok rows at finished
      cases finished
      simp [readPresented,presented_tag image record first,presented_roundtrip image record first,
        ih records rest,bind,Except.bind]

theorem readPresented_exact (records : List Record) (images : List Presented) (tail : List Record)
    (done : readPresented records = .ok (images,tail)) :
    ∃ rows, images.mapM presentedRecord = .ok rows ∧ records = rows ++ tail := by
  induction records generalizing images tail with
  | nil => cases done; exact ⟨[],rfl,rfl⟩
  | cons record records ih =>
      simp only [readPresented] at done
      split at done
      · obtain ⟨image,first,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
        obtain ⟨pair,recursive,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
        rcases pair with ⟨imagesTail,restTail⟩
        change Except.ok (image::imagesTail,restTail) = .ok (images,tail) at finished
        cases finished
        obtain ⟨rows,encoded,source⟩ := ih imagesTail tail recursive
        refine ⟨record::rows,?_,by simp [source]⟩
        simp [List.mapM_cons,presented_exact record image first,encoded]
      · cases done; exact ⟨[],rfl,rfl⟩

def MetadataRows (value : Option Metadata) (rows : List Record) : Prop :=
  match value with
  | none => rows = []
  | some value => ∃ record, metadataRecord value = .ok record ∧ rows = [record]

def AppInfoRows (value : Option AppInfo) (rows : List Record) : Prop :=
  match value with
  | none => rows = []
  | some value => ∃ record, appInfoRecord value = .ok record ∧ rows = [record]

theorem readMetadata_exact (records : List Record) (value : Option Metadata) (tail : List Record)
    (done : readMetadata records = .ok (value,tail)) :
    ∃ rows, MetadataRows value rows ∧ records = rows ++ tail := by
  cases records with
  | nil => cases done; exact ⟨[],rfl,rfl⟩
  | cons record records =>
    simp only [readMetadata] at done
    split at done
    · obtain ⟨metadata,parsed,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp done
      change Except.ok (some metadata,records) = .ok (value,tail) at finished
      cases finished
      exact ⟨[record],⟨record,metadata_exact record metadata parsed,rfl⟩,rfl⟩
    · cases done; exact ⟨[],rfl,rfl⟩

theorem readAppInfo_exact (records : List Record) (value : Option AppInfo) (tail : List Record)
    (done : readAppInfo records = .ok (value,tail)) :
    ∃ rows, AppInfoRows value rows ∧ records = rows ++ tail := by
  cases records with
  | nil => cases done; exact ⟨[],rfl,rfl⟩
  | cons record records =>
    simp only [readAppInfo] at done
    split at done
    · obtain ⟨info,parsed,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp done
      change Except.ok (some info,records) = .ok (value,tail) at finished
      cases finished
      exact ⟨[record],⟨record,appInfo_exact record info parsed,rfl⟩,rfl⟩
    · cases done; exact ⟨[],rfl,rfl⟩

/-- These are the actual optional-row expressions used by records. -/
def metadataRows (value : Option Metadata) : Except Error (List Record) :=
  match value with
  | none => pure [] | some value => do pure [← metadataRecord value]
def appInfoRows (value : Option AppInfo) : Except Error (List Record) :=
  match value with
  | none => pure [] | some value => do pure [← appInfoRecord value]

theorem metadataRows_image (value : Option Metadata) (rows : List Record)
    (done : metadataRows value = .ok rows) : MetadataRows value rows := by
  cases value with
  | none => cases done; rfl
  | some value =>
      obtain ⟨record,encoded,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp done
      change Except.ok [record] = .ok rows at finished
      cases finished
      exact ⟨record,encoded,rfl⟩

theorem appInfoRows_image (value : Option AppInfo) (rows : List Record)
    (done : appInfoRows value = .ok rows) : AppInfoRows value rows := by
  cases value with
  | none => cases done; rfl
  | some value =>
      obtain ⟨record,encoded,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp done
      change Except.ok [record] = .ok rows at finished
      cases finished
      exact ⟨record,encoded,rfl⟩

theorem metadataRows_encode (value : Option Metadata) (rows : List Record)
    (image : MetadataRows value rows) : metadataRows value = .ok rows := by
  cases value with
  | none => cases image; rfl
  | some value =>
      obtain ⟨record,encoded,rfl⟩ := image
      simp [metadataRows,encoded,bind,Except.bind]

theorem appInfoRows_encode (value : Option AppInfo) (rows : List Record)
    (image : AppInfoRows value rows) : appInfoRows value = .ok rows := by
  cases value with
  | none => cases image; rfl
  | some value =>
      obtain ⟨record,encoded,rfl⟩ := image
      simp [appInfoRows,encoded,bind,Except.bind]


theorem mapM_forall (forward : α → Except ε β) (predicate : β → Prop)
    (one : ∀ value image, forward value = .ok image → predicate image)
    (values : List α) (images : List β) (done : values.mapM forward = .ok images) :
    ∀ image ∈ images, predicate image := by
  induction values generalizing images with
  | nil => change Except.ok [] = .ok images at done; cases done; simp
  | cons value values ih =>
      simp only [List.mapM_cons] at done
      obtain ⟨image,first,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
      obtain ⟨tail,rest,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
      change Except.ok (image::tail) = .ok images at finished
      cases finished
      intro item member
      rcases List.mem_cons.mp member with same | member
      · subst item; exact one value image first
      · exact ih tail rest item member

theorem metadataRows_tag (value : Option Metadata) (rows : List Record) (image : MetadataRows value rows) :
    ∀ record ∈ rows, record.tag = 0x2630 := by
  cases value with
  | none => cases image; simp
  | some value =>
      obtain ⟨record,encoded,rfl⟩ := image
      intro item member
      have same : item = record := by simpa using member
      subst item
      exact metadata_tag value record encoded

theorem appInfoRows_tag (value : Option AppInfo) (rows : List Record) (image : AppInfoRows value rows) :
    ∀ record ∈ rows, record.tag = 0x2640 := by
  cases value with
  | none => cases image; simp
  | some value =>
      obtain ⟨record,encoded,rfl⟩ := image
      intro item member
      have same : item = record := by simpa using member
      subst item
      exact appInfo_tag value record encoded

theorem readOps_stop (rows : List Record) (none : ∀ record ∈ rows, isOp record = false) :
    readOps rows = .ok ([],rows) := by
  cases rows with
  | nil => rfl
  | cons record rest => simp [readOps,none record (by simp)]

theorem readPresented_stop (rows : List Record) (none : ∀ record ∈ rows, record.tag ≠ 0x2620) :
    readPresented rows = .ok ([],rows) := by
  cases rows with
  | nil => rfl
  | cons record rest => simp [readPresented,none record (by simp)]

theorem readMetadata_stop (rows : List Record) (none : ∀ record ∈ rows, record.tag ≠ 0x2630) :
    readMetadata rows = .ok (Option.none,rows) := by
  cases rows with
  | nil => rfl
  | cons record rest => simp [readMetadata,none record (by simp)]

theorem readMetadata_prefix (value : Option Metadata) (rows tail : List Record)
    (image : MetadataRows value rows) (fit : ∀ metadata, value = some metadata → MetadataFits metadata)
    (stop : readMetadata tail = .ok (none,tail)) : readMetadata (rows++tail) = .ok (value,tail) := by
  cases value with
  | none => cases image; exact stop
  | some value =>
      obtain ⟨record,encoded,rfl⟩ := image
      simp [readMetadata,metadata_tag value record encoded,metadata_roundtrip value record (fit value rfl) encoded,
        bind,Except.bind]

theorem readAppInfo_prefix (value : Option AppInfo) (rows tail : List Record)
    (image : AppInfoRows value rows) (stop : readAppInfo tail = .ok (none,tail)) :
    readAppInfo (rows++tail) = .ok (value,tail) := by
  cases value with
  | none => cases image; exact stop
  | some value =>
      obtain ⟨record,encoded,rfl⟩ := image
      simp [readAppInfo,appInfo_tag value record encoded,appInfo_roundtrip value record encoded,bind,Except.bind]

theorem metadataRows_size (value : Option Metadata) (rows : List Record) (image : MetadataRows value rows) :
    (rows.map recordSize).sum = (match value with | none => 0 | some m => packedRecordSize 15 (metadataCodeSize m)) := by
  cases value with
  | none => cases image; rfl
  | some value =>
      obtain ⟨record,encoded,rfl⟩ := image
      simp [metadata_size value record encoded]

theorem appInfoRows_size (value : Option AppInfo) (rows : List Record) (image : AppInfoRows value rows) :
    (rows.map recordSize).sum = (match value with | none => 0 | some a => packedRecordSize 2 a.descriptor.length) := by
  cases value with
  | none => cases image; rfl
  | some value =>
      obtain ⟨record,encoded,rfl⟩ := image
      simp [appInfo_size value record encoded]

theorem records_factored (message : Message) : records message = (do
    let images ← message.presented.mapM presentedRecord
    let metadata ← metadataRows message.metadata
    let info ← appInfoRows message.appInfo
    pure ([headerRecord message.header] ++ message.ops.map opRecord ++ images ++ metadata ++ info)) := by
  cases metadataEq : message.metadata <;> cases infoEq : message.appInfo <;>
    simp [records,metadataRows,appInfoRows,metadataEq,infoEq,bind_assoc]

theorem records_image (message : Message) (rows : List Record) (done : records message = .ok rows) :
    ∃ images metadata info,
      message.presented.mapM presentedRecord = .ok images ∧ MetadataRows message.metadata metadata ∧
      AppInfoRows message.appInfo info ∧
      rows = [headerRecord message.header] ++ message.ops.map opRecord ++ images ++ metadata ++ info := by
  rw [records_factored] at done
  obtain ⟨images,imagesDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
  obtain ⟨metadata,metadataDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  obtain ⟨info,infoDone,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  change Except.ok ([headerRecord message.header] ++ message.ops.map opRecord ++ images ++ metadata ++ info) = .ok rows at finished
  exact ⟨images,metadata,info,imagesDone,metadataRows_image _ _ metadataDone,
    appInfoRows_image _ _ infoDone,(Except.ok.inj finished).symm⟩
end Lakeport.Web.Wire2.Reply2.Structural
