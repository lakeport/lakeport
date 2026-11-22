import HarborContract.Wire
/-! Frozen legacy `format=lp1` contract, including its author metadata and icon field. -/
namespace Harbor.Contract.V1
open LakeportEffects
inductive Request where
  | send (channel client replyTo author authorName authorRole authorColor body : String)
  | toggleReact (channel message emoji user : String)
  | typing (channel user name : String) (active : Bool)
  | sub (channel user name : String)
  | ping
  deriving DecidableEq, Repr
inductive Response where
  | guild (id name code accent iconKind : String)
  | chan (id guild category name topic kind : String)
  | msg (seq : Nat) (id channel client replyTo author authorName authorRole authorColor created reactions body : String)
  | react (channel message spec : String)
  | typing (channel user name : String) (active : Bool)
  | presence (channel : String) (count : Nat) (names : String)
  | ack (channel client : String) (seq : Nat) (message : String)
  | error (text : String)
  | pong
  deriving DecidableEq, Repr

def Request.fields : Request → List String
  | .send a b c d e f g h => ["SEND", a,b,c,d,e,f,g,h]
  | .toggleReact a b c d => ["TOGGLE_REACT",a,b,c,d]
  | .typing a b c d => ["TYPING",a,b,c,Wire.boolField d]
  | .sub a b c => ["SUB",a,b,c]
  | .ping => ["PING"]
def Request.ofFields : List String → Option Request
  | ["SEND",a,b,c,d,e,f,g,h] => some (.send a b c d e f g h)
  | ["TOGGLE_REACT",a,b,c,d] => some (.toggleReact a b c d)
  | ["TYPING",a,b,c,d] => (Wire.parseBool? d).map (.typing a b c)
  | ["SUB",a,b,c] => some (.sub a b c)
  | ["PING"] => some .ping
  | _ => none

def Response.fields : Response → List String
  | .guild a b c d e => ["GUILD",a,b,c,d,e]
  | .chan a b c d e f => ["CHAN",a,b,c,d,e,f]
  | .msg n a b c d e f g h i j k => ["MSG",Nat.repr n,a,b,c,d,e,f,g,h,i,j,k]
  | .react a b c => ["REACT",a,b,c]
  | .typing a b c d => ["TYPING",a,b,c,Wire.boolField d]
  | .presence a n b => ["PRESENCE",a,Nat.repr n,b]
  | .ack a b n c => ["ACK",a,b,Nat.repr n,c]
  | .error a => ["ERROR",a]
  | .pong => ["PONG"]
def Response.ofFields : List String → Option Response
  | ["GUILD",a,b,c,d,e] => some (.guild a b c d e)
  | ["CHAN",a,b,c,d,e,f] => some (.chan a b c d e f)
  | ["MSG",n,a,b,c,d,e,f,g,h,i,j,k] => (parseDecimalNat? n).map (.msg · a b c d e f g h i j k)
  | ["REACT",a,b,c] => some (.react a b c)
  | ["TYPING",a,b,c,d] => (Wire.parseBool? d).map (.typing a b c)
  | ["PRESENCE",a,n,b] => (parseDecimalNat? n).map (.presence a · b)
  | ["ACK",a,b,n,c] => (parseDecimalNat? n).map (.ack a b · c)
  | ["ERROR",a] => some (.error a)
  | ["PONG"] => some .pong
  | _ => none

def encodeRequest (r : Request) : String := Wire.encodeFields r.fields
def decodeRequest (s : String) : Option Request := Request.ofFields (Wire.decodeFields s)
def encodeResponse (r : Response) : String := Wire.encodeFields r.fields
def decodeResponse (s : String) : Option Response := Response.ofFields (Wire.decodeFields s)
end Harbor.Contract.V1
