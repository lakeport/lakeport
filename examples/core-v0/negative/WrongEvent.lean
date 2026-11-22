import ViewApi
open ViewApi
def bad : View Counter.Event Empty := <Button props={{ label := "Submit", bindings := .ofList [⟨.click, Form.Event.submit⟩] }}/>
