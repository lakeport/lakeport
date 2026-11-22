import LakeportStyle
namespace App
open LakeportStyle Lakeport.Signals

def view (dark : Bool) : StyledView Unit Unit :=
  <main class="min-h-screen bg-stone-100 p-8" data-theme={if dark then "dark" else "light"}>
    <section class="flex flex-col gap-6 rounded-xl bg-white p-6 shadow-md dark:bg-stone-900">
      <h1 class="text-2xl font-semibold text-teal-700">Tailwind native parity</h1>
      <div class="h-24 w-64 rounded-xl bg-linear-to-r from-teal-500 to-sky-500 shadow-lg" />
      <div class="w-64 rounded-xl bg-teal-50 p-4 ring-2 ring-teal-600/20">Ring and palette</div>
      <div class="w-64 translate-x-2 rotate-6 rounded-xl bg-sky-200 p-4" data-active="true">Transform</div>
      <p class="text-stone-900 data-[active=true]:text-teal-700" data-active="true">Active attribute</p>
      <button class="rounded-xl bg-teal-500 p-4 shadow-sm hover:shadow-lg" onClick={()}>Toggle dark</button>
    </section>
  </main>

def app : StyledApp Bool Unit Unit Unit Term where
  initial := fun _ => false
  view := view
  handleEvent := fun s _ _ => some (!s, [])
  edit := fun _ _ _ => none
  message := fun s _ => (s, [])
  decodeNamed := fun _ _ => .error (.codec .badTag)
  commandImage := fun _ => Named.natCommandImage
  appCommit := fun s => if s then 1 else 0
  descriptor := "tailwind-parity/1"
end App
