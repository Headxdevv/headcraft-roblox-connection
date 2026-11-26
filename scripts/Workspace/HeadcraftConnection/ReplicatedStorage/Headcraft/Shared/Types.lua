--!strict
export type Severity = "Information" | "Low" | "Medium" | "High" | "Critical"
export type Detection = { Id: string, UserId: number, Category: string, Severity: Severity, Confidence: number, RiskScore: number, Timestamp: number, Metadata: {[string]: any} }
export type ModerationRecord = { Id: string, Type: "Ban" | "TempBan" | "Unban" | "Warn" | "Kick" | "Mute" | "Unmute", UserId: number, ModeratorId: number, Reason: string, Timestamp: number, ExpiresAt: number?, Source: "Command" | "AntiCheat" | "Backend" | "UI" }
export type CommandResult = { success: boolean, message: string, data: any? }
export type Suggestion = { text: string, display: string, description: string? }
export type ActivityItem = { Id: string, Kind: string, Message: string, Timestamp: number, UserId: number? }
return {}
