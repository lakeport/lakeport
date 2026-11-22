import Lakeport.View.Syntax
open ViewApi Lakeport.View.Controls
namespace ViewAuthoringProbe
inductive Event where | press
inductive Field where | name
structure CardProps where
  title : String
def Card (props : CardProps) : View Event Field := .text props.title
namespace Qualified
def Card (props : CardProps) : View Event Field := .text props.title
end Qualified
def TextField (props : CardProps) : View Event Field := .text props.title

def single : View Event Field := <Text value={"hello"}/>
theorem single_exact : single = View.text "hello" := rfl
def button : View Event Field := <Button label={"Go"} enabled={true} bindings={.ofList [⟨.click, Event.press⟩]}/>
theorem button_exact : button = .element { content := .button, label := "Go", enabled := true, bindings := .ofList [⟨.click, Event.press⟩] } [(.position 0, .text "Go")] := rfl
def input : View Event Field := <Input label={"Name"} content={.input { value := "Ada", field := Field.name }}/>
theorem input_exact : input = .element { content := .input { value := "Ada", field := Field.name }, label := "Name" } [] := rfl
def custom : View Event Field := <Card title={"custom"}/>
theorem custom_exact : custom = View.text "custom" := rfl
def qualified : View Event Field := <Qualified.Card title={"qualified"}/>
theorem qualified_exact : qualified = View.text "qualified" := rfl
def prefixTag : View Event Field := <TextField title={"prefix"}/>
theorem prefix_exact : prefixTag = View.text "prefix" := rfl
def nested : View Event Field := <Group>"a"<Group><Text value={"b"}/></Group>{single}</Group>
theorem nested_exact : nested = View.group [View.text "a", View.group [View.text "b"], View.text "hello"] := rfl
def empty : View Event Field := <Group></Group>
theorem empty_exact : empty = View.group [] := rfl
def adjacent : View Event Field := id <Text value={"adjacent"}/>
theorem adjacent_exact : adjacent = View.text "adjacent" := rfl
def comparison : Bool := decide (2 < 3)
theorem comparison_exact : comparison = true := rfl
def once : View Event Field := <Text value={(fun x => x ++ "!") "once"}/>
theorem once_exact : once = View.text "once!" := rfl
end ViewAuthoringProbe
