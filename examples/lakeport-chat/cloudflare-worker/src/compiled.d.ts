declare module '*.wasm' { const module: WebAssembly.Module; export default module; }
declare module '*.js' { const create: (options: any) => Promise<any>; export default create; }
