import { Readable, Writable } from "node:stream";

export interface JsonRpcMessage {
  jsonrpc: "2.0";
  id?: number | string | null;
  method?: string;
  params?: unknown;
  result?: unknown;
  error?: {
    code: number;
    message: string;
    data?: unknown;
  };
}

export type RequestHandler = (params: unknown, id: number | string) => Promise<unknown> | unknown;
export type NotificationHandler = (params: unknown) => Promise<void> | void;

interface PendingRequest {
  resolve: (value: unknown) => void;
  reject: (err: Error) => void;
  timer?: NodeJS.Timeout;
}

export class RpcConnection {
  private readonly input: Readable;
  private readonly output: Writable;
  private buffer: Buffer = Buffer.alloc(0);
  private nextId = 1;
  private readonly pending = new Map<number | string, PendingRequest>();
  private readonly requestHandlers = new Map<string, RequestHandler>();
  private readonly notificationHandlers = new Map<string, NotificationHandler>();
  private fallbackRequestHandler?: (method: string, params: unknown, id: number | string) => Promise<unknown>;
  private fallbackNotificationHandler?: (method: string, params: unknown) => Promise<void> | void;
  private closed = false;
  private readonly onError?: (err: Error) => void;
  private readonly onClose?: () => void;

  constructor(
    input: Readable,
    output: Writable,
    opts?: { onError?: (err: Error) => void; onClose?: () => void }
  ) {
    this.input = input;
    this.output = output;
    this.onError = opts?.onError;
    this.onClose = opts?.onClose;
  }

  public onRequest(method: string, handler: RequestHandler): void {
    this.requestHandlers.set(method, handler);
  }

  public onNotification(method: string, handler: NotificationHandler): void {
    this.notificationHandlers.set(method, handler);
  }

  public onUnhandledRequest(
    handler: (method: string, params: unknown, id: number | string) => Promise<unknown>
  ): void {
    this.fallbackRequestHandler = handler;
  }

  public onUnhandledNotification(
    handler: (method: string, params: unknown) => Promise<void> | void
  ): void {
    this.fallbackNotificationHandler = handler;
  }

  public listen(): void {
    this.input.on("data", (chunk: Buffer) => {
      this.buffer = Buffer.concat([this.buffer, chunk]);
      this.drainBuffer();
    });
    this.input.on("end", () => this.handleClose());
    this.input.on("close", () => this.handleClose());
    this.input.on("error", (err) => this.onError?.(err));
  }

  public sendRequest<T = unknown>(
    method: string,
    params?: unknown,
    timeoutMs = 30_000
  ): Promise<T> {
    if (this.closed) {
      return Promise.reject(new Error(`RPC connection closed before sending ${method}`));
    }
    const id = this.nextId++;
    return new Promise<T>((resolve, reject) => {
      const entry: PendingRequest = {
        resolve: resolve as (value: unknown) => void,
        reject
      };
      if (timeoutMs > 0) {
        entry.timer = setTimeout(() => {
          this.pending.delete(id);
          reject(new Error(`LSP request '${method}' timed out after ${timeoutMs}ms`));
        }, timeoutMs);
      }
      this.pending.set(id, entry);
      this.writeMessage({ jsonrpc: "2.0", id, method, params });
    });
  }

  public sendNotification(method: string, params?: unknown): void {
    if (this.closed) return;
    this.writeMessage({ jsonrpc: "2.0", method, params });
  }

  public sendResponse(id: number | string | null, result: unknown): void {
    if (this.closed) return;
    this.writeMessage({ jsonrpc: "2.0", id, result });
  }

  public sendError(id: number | string | null, code: number, message: string, data?: unknown): void {
    if (this.closed) return;
    this.writeMessage({
      jsonrpc: "2.0",
      id,
      error: data !== undefined ? { code, message, data } : { code, message }
    });
  }

  public dispose(): void {
    this.handleClose();
  }

  private handleClose(): void {
    if (this.closed) return;
    this.closed = true;
    for (const [, entry] of this.pending) {
      if (entry.timer) clearTimeout(entry.timer);
      entry.reject(new Error("RPC connection closed"));
    }
    this.pending.clear();
    this.onClose?.();
  }

  private writeMessage(msg: JsonRpcMessage): void {
    try {
      const json = JSON.stringify(msg);
      const byteLength = Buffer.byteLength(json, "utf8");
      const frame = `Content-Length: ${byteLength}\r\n\r\n${json}`;
      this.output.write(frame, "utf8");
    } catch (err) {
      this.onError?.(err instanceof Error ? err : new Error(String(err)));
    }
  }

  private drainBuffer(): void {
    while (true) {
      const headerEnd = this.buffer.indexOf("\r\n\r\n");
      if (headerEnd === -1) return;

      const headerStr = this.buffer.subarray(0, headerEnd).toString("ascii");
      const match = /Content-Length:\s*(\d+)/i.exec(headerStr);
      if (!match) {
        // Skip corrupted prefix up to past header delimiter
        this.buffer = this.buffer.subarray(headerEnd + 4);
        continue;
      }

      const contentLength = parseInt(match[1], 10);
      const totalLength = headerEnd + 4 + contentLength;
      if (this.buffer.length < totalLength) return;

      const bodyStr = this.buffer.subarray(headerEnd + 4, totalLength).toString("utf8");
      this.buffer = this.buffer.subarray(totalLength);

      let msg: JsonRpcMessage;
      try {
        msg = JSON.parse(bodyStr) as JsonRpcMessage;
      } catch (err) {
        this.onError?.(err instanceof Error ? err : new Error(String(err)));
        continue;
      }

      void this.dispatch(msg);
    }
  }

  private async dispatch(msg: JsonRpcMessage): Promise<void> {
    const hasMethod = typeof msg.method === "string";
    const hasId = msg.id !== undefined && msg.id !== null;

    // Incoming response to one of our outgoing requests
    if (!hasMethod && hasId) {
      const entry = this.pending.get(msg.id!);
      if (!entry) return;
      this.pending.delete(msg.id!);
      if (entry.timer) clearTimeout(entry.timer);
      if (msg.error) {
        const err = new Error(msg.error.message || "LSP error");
        (err as Error & { code?: number; data?: unknown }).code = msg.error.code;
        (err as Error & { code?: number; data?: unknown }).data = msg.error.data;
        entry.reject(err);
      } else {
        entry.resolve(msg.result);
      }
      return;
    }

    // Incoming request
    if (hasMethod && hasId) {
      const method = msg.method!;
      const handler = this.requestHandlers.get(method);
      try {
        let result: unknown;
        if (handler) {
          result = await handler(msg.params, msg.id!);
        } else if (this.fallbackRequestHandler) {
          result = await this.fallbackRequestHandler(method, msg.params, msg.id!);
        } else {
          this.sendError(msg.id!, -32601, `Method not found: ${method}`);
          return;
        }
        this.sendResponse(msg.id!, result === undefined ? null : result);
      } catch (err) {
        const e = err as Error & { code?: number; data?: unknown };
        this.sendError(msg.id!, e.code ?? -32603, e.message || String(err), e.data);
      }
      return;
    }

    // Incoming notification
    if (hasMethod && !hasId) {
      const method = msg.method!;
      const handler = this.notificationHandlers.get(method);
      try {
        if (handler) {
          await handler(msg.params);
        } else if (this.fallbackNotificationHandler) {
          await this.fallbackNotificationHandler(method, msg.params);
        }
      } catch (err) {
        this.onError?.(err instanceof Error ? err : new Error(String(err)));
      }
    }
  }
}
