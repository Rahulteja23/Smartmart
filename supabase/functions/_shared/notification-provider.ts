export type NotificationChannel = 'email' | 'sms' | 'whatsapp';

export interface NotificationMessage {
  channel: NotificationChannel;
  recipient: string;
  template: string;
  subject: string;
  body: string;
  metadata?: Record<string, string>;
}

export interface NotificationResult {
  provider: string;
  status: 'captured_dev' | 'sent' | 'failed';
  providerMessageId: string | null;
  errorMessage: string | null;
}

export interface NotificationProvider {
  readonly name: string;
  send(msg: NotificationMessage): Promise<NotificationResult>;
}

export class DevCaptureNotificationProvider implements NotificationProvider {
  readonly name = 'dev_capture';

  async send(msg: NotificationMessage): Promise<NotificationResult> {
    if (!msg.recipient.trim() || !msg.body.trim()) {
      return {
        provider: this.name,
        status: 'failed',
        providerMessageId: null,
        errorMessage: 'Recipient and body are required',
      };
    }
    return {
      provider: this.name,
      status: 'captured_dev',
      providerMessageId: `dev_${msg.channel}_${crypto.randomUUID()}`,
      errorMessage: null,
    };
  }
}

export class WebhookEmailProvider implements NotificationProvider {
  readonly name = 'configured_email_api';
  private readonly endpoint: string;
  private readonly apiKey: string;
  private readonly transport: typeof fetch;

  constructor(endpoint: string, apiKey: string, transport: typeof fetch = fetch) {
    if (!endpoint.startsWith('https://') || !apiKey) {
      throw new Error('Valid HTTPS email endpoint and API key required');
    }
    this.endpoint = endpoint;
    this.apiKey = apiKey;
    this.transport = transport;
  }

  async send(msg: NotificationMessage): Promise<NotificationResult> {
    if (msg.channel !== 'email') {
      throw new Error('WebhookEmailProvider only supports email channel');
    }
    try {
      const response = await this.transport(this.endpoint, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${this.apiKey}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          to: msg.recipient,
          subject: msg.subject,
          text: msg.body,
          template: msg.template,
        }),
        signal: AbortSignal.timeout(10000),
      });
      if (!response.ok) {
        return {
          provider: this.name,
          status: 'failed',
          providerMessageId: null,
          errorMessage: `Provider HTTP ${response.status}`,
        };
      }
      const data = (await response.json().catch(() => ({}))) as { id?: unknown };
      return {
        provider: this.name,
        status: 'sent',
        providerMessageId: typeof data.id === 'string' ? data.id : null,
        errorMessage: null,
      };
    } catch (err) {
      return {
        provider: this.name,
        status: 'failed',
        providerMessageId: null,
        errorMessage: err instanceof Error ? err.message : 'Network error',
      };
    }
  }
}

export class WebhookMessagingProvider implements NotificationProvider {
  readonly name = 'configured_messaging_api';
  private readonly endpoint: string;
  private readonly apiKey: string;
  private readonly transport: typeof fetch;

  constructor(endpoint: string, apiKey: string, transport: typeof fetch = fetch) {
    if (!endpoint.startsWith('https://') || !apiKey) {
      throw new Error('Valid HTTPS messaging endpoint and API key required');
    }
    this.endpoint = endpoint;
    this.apiKey = apiKey;
    this.transport = transport;
  }

  async send(msg: NotificationMessage): Promise<NotificationResult> {
    if (msg.channel !== 'sms' && msg.channel !== 'whatsapp') {
      throw new Error('WebhookMessagingProvider only supports sms or whatsapp');
    }
    try {
      const response = await this.transport(this.endpoint, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${this.apiKey}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          channel: msg.channel,
          to: msg.recipient,
          body: msg.body,
          template: msg.template,
        }),
        signal: AbortSignal.timeout(10000),
      });
      if (!response.ok) {
        return {
          provider: this.name,
          status: 'failed',
          providerMessageId: null,
          errorMessage: `Provider HTTP ${response.status}`,
        };
      }
      const data = (await response.json().catch(() => ({}))) as { id?: unknown };
      return {
        provider: this.name,
        status: 'sent',
        providerMessageId: typeof data.id === 'string' ? data.id : null,
        errorMessage: null,
      };
    } catch (err) {
      return {
        provider: this.name,
        status: 'failed',
        providerMessageId: null,
        errorMessage: err instanceof Error ? err.message : 'Network error',
      };
    }
  }
}

export function selectNotificationProvider(
  channel: NotificationChannel,
  env: (key: string) => string,
): NotificationProvider {
  if (channel === 'email') {
    const key = env('EMAIL_PROVIDER_API_KEY');
    const url = env('EMAIL_PROVIDER_ENDPOINT');
    if (key && url.startsWith('https://')) {
      return new WebhookEmailProvider(url, key);
    }
  } else {
    const key = env('MESSAGING_PROVIDER_API_KEY');
    const url = env('MESSAGING_PROVIDER_ENDPOINT');
    if (key && url.startsWith('https://')) {
      return new WebhookMessagingProvider(url, key);
    }
  }
  return new DevCaptureNotificationProvider();
}
