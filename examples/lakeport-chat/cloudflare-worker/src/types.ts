export interface Env { ATTACHMENTS?: R2Bucket; ATTACHMENTS_V1?: string; DB: D1Database; CHAT_ROOM: DurableObjectNamespace }
export type Row = Record<string, any>;
/** Wire format of a response or socket: JSON, legacy LP1 (v1) or structured LP1 v2. */
export type Format = 'json' | 'lp1' | 'lp1v2';
export interface Command {
  type: string;
  channelId?: string; clientMsgId?: string; threadId?: string; replyTo?: string; parentId?: string;
  authorId?: string; authorName?: string; authorRole?: string; authorColor?: string; body?: string;
  messageId?: string; emoji?: string; userId?: string; userName?: string; active?: boolean;
  id?: string; title?: string; tags?: string[];
  /** Set for v1 commands so replies use v1 framing. */
  legacy?: boolean;
}
export interface SeedUser { id: string; name: string; short: string; title: string; role: string; color: string; avatar: string; presence: string; status: string }
export interface SeedGuild { id: string; name: string; code: string; accent: string; tagline: string }
export interface SeedChannel { id: string; guild: string; category: string; name: string; topic: string; kind: string }
export interface SeedMessage { seq: number; id: string; channel: string; author: string; stamp: number; body: string; reactions: string; thread: string; replyTo: string; pinned: boolean }
export interface SeedThread { id: string; channel: string; parent: string; title: string; author: string; tags: string[]; solved: boolean; pinned: boolean; following: boolean; activity: number; created: number; lastActive: string }
export interface SeedVoice { room: string; members: string[] }
