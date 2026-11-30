
export type Json = string | number | boolean | null | { [key: string]: Json | undefined } | Json[]

export type Database = {
  
  "graphql_public": {
          Tables: {
            [_ in never]: never
          }
          Views: {
            [_ in never]: never
          }
          Functions: {
            "graphql":
{ Args: { "extensions"?: Json,"operationName"?: string,"query"?: string,"variables"?: Json }; Returns: Json
                           }
          }
          Enums: {
            [_ in never]: never
          }
          CompositeTypes: {
            [_ in never]: never
          }
        },"public": {
          Tables: {
            "announcements": {
                  Row: {
                    "community_id": string,"covers_from": string,"covers_to": string,"created_at": string,"due_at": string,"id": string,"note": string | null,"notified_backup_at": string | null,"notified_primary_at": string | null,"requested_by": string | null,"sent_at": string | null,"sent_by": string | null,"sent_via": string | null,"snapshot_data": Json | null,"snapshot_text": string | null,"status": Database["public"]['Enums']["announcement_status"],"type": Database["public"]['Enums']["announcement_type"]
                  }
                  ComputedFields: never
                  Insert: {
                    "community_id": string,"covers_from": string,"covers_to": string,"created_at"?: string,"due_at"?: string,"id"?: string,"note"?: string | null,"notified_backup_at"?: string | null,"notified_primary_at"?: string | null,"requested_by"?: string | null,"sent_at"?: string | null,"sent_by"?: string | null,"sent_via"?: string | null,"snapshot_data"?: Json | null,"snapshot_text"?: string | null,"status"?: Database["public"]['Enums']["announcement_status"],"type": Database["public"]['Enums']["announcement_type"]
                  }
                  Update: {
                    "community_id"?: string,"covers_from"?: string,"covers_to"?: string,"created_at"?: string,"due_at"?: string,"id"?: string,"note"?: string | null,"notified_backup_at"?: string | null,"notified_primary_at"?: string | null,"requested_by"?: string | null,"sent_at"?: string | null,"sent_by"?: string | null,"sent_via"?: string | null,"snapshot_data"?: Json | null,"snapshot_text"?: string | null,"status"?: Database["public"]['Enums']["announcement_status"],"type"?: Database["public"]['Enums']["announcement_type"]
                  }
                  Relationships: [
                    {
      foreignKeyName: "announcements_community_id_fkey"
      columns: ["community_id"]
isOneToOne: false
      referencedRelation: "communities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "announcements_requested_by_fkey"
      columns: ["requested_by"]
isOneToOne: false
      referencedRelation: "people"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "announcements_requested_by_fkey"
      columns: ["requested_by"]
isOneToOne: false
      referencedRelation: "people_directory"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "announcements_sent_by_fkey"
      columns: ["sent_by"]
isOneToOne: false
      referencedRelation: "people"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "announcements_sent_by_fkey"
      columns: ["sent_by"]
isOneToOne: false
      referencedRelation: "people_directory"
      referencedColumns: ["id"]
    }
                  ]
                },"announcers": {
                  Row: {
                    "community_id": string,"person_id": string,"priority": number
                  }
                  ComputedFields: never
                  Insert: {
                    "community_id": string,"person_id": string,"priority": number
                  }
                  Update: {
                    "community_id"?: string,"person_id"?: string,"priority"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "announcers_community_id_fkey"
      columns: ["community_id"]
isOneToOne: false
      referencedRelation: "communities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "announcers_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "people"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "announcers_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "people_directory"
      referencedColumns: ["id"]
    }
                  ]
                },"assignment_roles": {
                  Row: {
                    "active": boolean,"group_id": string,"id": string,"name": string,"slots": number,"sort": number
                  }
                  ComputedFields: never
                  Insert: {
                    "active"?: boolean,"group_id": string,"id"?: string,"name": string,"slots"?: number,"sort"?: number
                  }
                  Update: {
                    "active"?: boolean,"group_id"?: string,"id"?: string,"name"?: string,"slots"?: number,"sort"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "assignment_roles_group_id_fkey"
      columns: ["group_id"]
isOneToOne: false
      referencedRelation: "groups"
      referencedColumns: ["id"]
    }
                  ]
                },"assignments": {
                  Row: {
                    "assignment_role_id": string,"date": string,"id": string,"name_id": string,"sort": number
                  }
                  ComputedFields: never
                  Insert: {
                    "assignment_role_id": string,"date": string,"id"?: string,"name_id": string,"sort"?: number
                  }
                  Update: {
                    "assignment_role_id"?: string,"date"?: string,"id"?: string,"name_id"?: string,"sort"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "assignments_assignment_role_id_fkey"
      columns: ["assignment_role_id"]
isOneToOne: false
      referencedRelation: "assignment_roles"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "assignments_name_id_fkey"
      columns: ["name_id"]
isOneToOne: false
      referencedRelation: "names"
      referencedColumns: ["id"]
    }
                  ]
                },"blackouts": {
                  Row: {
                    "applies_to": Database["public"]['Enums']["blackout_scope"],"community_id": string | null,"date": string,"id": string,"reason": string
                  }
                  ComputedFields: never
                  Insert: {
                    "applies_to"?: Database["public"]['Enums']["blackout_scope"],"community_id"?: string | null,"date": string,"id"?: string,"reason": string
                  }
                  Update: {
                    "applies_to"?: Database["public"]['Enums']["blackout_scope"],"community_id"?: string | null,"date"?: string,"id"?: string,"reason"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "blackouts_community_id_fkey"
      columns: ["community_id"]
isOneToOne: false
      referencedRelation: "communities"
      referencedColumns: ["id"]
    }
                  ]
                },"communities": {
                  Row: {
                    "has_sunday": boolean,"id": string,"name": string,"slug": string,"sort": number
                  }
                  ComputedFields: never
                  Insert: {
                    "has_sunday"?: boolean,"id"?: string,"name": string,"slug": string,"sort"?: number
                  }
                  Update: {
                    "has_sunday"?: boolean,"id"?: string,"name"?: string,"slug"?: string,"sort"?: number
                  }
                  Relationships: [
                    
                  ]
                },"community_schedules": {
                  Row: {
                    "activity_cadence": Database["public"]['Enums']["activity_cadence"],"community_id": string,"digest_time": string,"digest_weekday": number,"reminder_time": string,"schedule_version_id": string,"sunday_lesson_end": string | null,"sunday_lesson_start": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "activity_cadence": Database["public"]['Enums']["activity_cadence"],"community_id": string,"digest_time"?: string,"digest_weekday"?: number,"reminder_time"?: string,"schedule_version_id": string,"sunday_lesson_end"?: string | null,"sunday_lesson_start"?: string | null
                  }
                  Update: {
                    "activity_cadence"?: Database["public"]['Enums']["activity_cadence"],"community_id"?: string,"digest_time"?: string,"digest_weekday"?: number,"reminder_time"?: string,"schedule_version_id"?: string,"sunday_lesson_end"?: string | null,"sunday_lesson_start"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "community_schedules_community_id_fkey"
      columns: ["community_id"]
isOneToOne: false
      referencedRelation: "communities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "community_schedules_schedule_version_id_fkey"
      columns: ["schedule_version_id"]
isOneToOne: false
      referencedRelation: "schedule_versions"
      referencedColumns: ["id"]
    }
                  ]
                },"gathering_groups": {
                  Row: {
                    "gathering_id": string,"group_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "gathering_id": string,"group_id": string
                  }
                  Update: {
                    "gathering_id"?: string,"group_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "gathering_groups_gathering_id_fkey"
      columns: ["gathering_id"]
isOneToOne: false
      referencedRelation: "gatherings"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "gathering_groups_group_id_fkey"
      columns: ["group_id"]
isOneToOne: false
      referencedRelation: "groups"
      referencedColumns: ["id"]
    }
                  ]
                },"gathering_people": {
                  Row: {
                    "gathering_id": string,"id": string,"name_id": string,"slot": Database["public"]['Enums']["person_slot"],"sort": number
                  }
                  ComputedFields: never
                  Insert: {
                    "gathering_id": string,"id"?: string,"name_id": string,"slot": Database["public"]['Enums']["person_slot"],"sort"?: number
                  }
                  Update: {
                    "gathering_id"?: string,"id"?: string,"name_id"?: string,"slot"?: Database["public"]['Enums']["person_slot"],"sort"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "gathering_people_gathering_id_fkey"
      columns: ["gathering_id"]
isOneToOne: false
      referencedRelation: "gatherings"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "gathering_people_name_id_fkey"
      columns: ["name_id"]
isOneToOne: false
      referencedRelation: "names"
      referencedColumns: ["id"]
    }
                  ]
                },"gatherings": {
                  Row: {
                    "created_at": string,"created_by": string | null,"customized": boolean,"date": string,"end_time": string | null,"holds_gym": boolean,"id": string,"kind": Database["public"]['Enums']["gathering_kind"],"lesson_url": string | null,"location_id": string | null,"merged_into_id": string | null,"notes": string | null,"origin": Database["public"]['Enums']["gathering_origin"],"override_reason": string | null,"place_name": string | null,"private_address": string | null,"schedule_version_id": string | null,"slot_group_id": string | null,"start_time": string | null,"status": Database["public"]['Enums']["gathering_status"],"title": string | null,"updated_at": string,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"customized"?: boolean,"date": string,"end_time"?: string | null,"holds_gym"?: boolean,"id"?: string,"kind": Database["public"]['Enums']["gathering_kind"],"lesson_url"?: string | null,"location_id"?: string | null,"merged_into_id"?: string | null,"notes"?: string | null,"origin"?: Database["public"]['Enums']["gathering_origin"],"override_reason"?: string | null,"place_name"?: string | null,"private_address"?: string | null,"schedule_version_id"?: string | null,"slot_group_id"?: string | null,"start_time"?: string | null,"status"?: Database["public"]['Enums']["gathering_status"],"title"?: string | null,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"customized"?: boolean,"date"?: string,"end_time"?: string | null,"holds_gym"?: boolean,"id"?: string,"kind"?: Database["public"]['Enums']["gathering_kind"],"lesson_url"?: string | null,"location_id"?: string | null,"merged_into_id"?: string | null,"notes"?: string | null,"origin"?: Database["public"]['Enums']["gathering_origin"],"override_reason"?: string | null,"place_name"?: string | null,"private_address"?: string | null,"schedule_version_id"?: string | null,"slot_group_id"?: string | null,"start_time"?: string | null,"status"?: Database["public"]['Enums']["gathering_status"],"title"?: string | null,"updated_at"?: string,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "gatherings_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "people"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "gatherings_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "people_directory"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "gatherings_location_id_fkey"
      columns: ["location_id"]
isOneToOne: false
      referencedRelation: "locations"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "gatherings_merged_into_id_fkey"
      columns: ["merged_into_id"]
isOneToOne: false
      referencedRelation: "gatherings"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "gatherings_schedule_version_id_fkey"
      columns: ["schedule_version_id"]
isOneToOne: false
      referencedRelation: "schedule_versions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "gatherings_slot_group_id_fkey"
      columns: ["slot_group_id"]
isOneToOne: false
      referencedRelation: "groups"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "gatherings_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "people"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "gatherings_updated_by_fkey"
      columns: ["updated_by"]
isOneToOne: false
      referencedRelation: "people_directory"
      referencedColumns: ["id"]
    }
                  ]
                },"group_leaders": {
                  Row: {
                    "group_id": string,"person_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "group_id": string,"person_id": string
                  }
                  Update: {
                    "group_id"?: string,"person_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "group_leaders_group_id_fkey"
      columns: ["group_id"]
isOneToOne: false
      referencedRelation: "groups"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "group_leaders_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "people"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "group_leaders_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "people_directory"
      referencedColumns: ["id"]
    }
                  ]
                },"group_set_members": {
                  Row: {
                    "group_id": string,"set_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "group_id": string,"set_id": string
                  }
                  Update: {
                    "group_id"?: string,"set_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "group_set_members_group_id_fkey"
      columns: ["group_id"]
isOneToOne: false
      referencedRelation: "groups"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "group_set_members_set_id_fkey"
      columns: ["set_id"]
isOneToOne: false
      referencedRelation: "group_sets"
      referencedColumns: ["id"]
    }
                  ]
                },"group_sets": {
                  Row: {
                    "community_id": string,"id": string,"name": string,"sort": number
                  }
                  ComputedFields: never
                  Insert: {
                    "community_id": string,"id"?: string,"name": string,"sort"?: number
                  }
                  Update: {
                    "community_id"?: string,"id"?: string,"name"?: string,"sort"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "group_sets_community_id_fkey"
      columns: ["community_id"]
isOneToOne: false
      referencedRelation: "communities"
      referencedColumns: ["id"]
    }
                  ]
                },"groups": {
                  Row: {
                    "active": boolean,"community_id": string,"id": string,"lesson_audience": string | null,"name": string,"sort": number,"split_from_group_id": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "active"?: boolean,"community_id": string,"id"?: string,"lesson_audience"?: string | null,"name": string,"sort"?: number,"split_from_group_id"?: string | null
                  }
                  Update: {
                    "active"?: boolean,"community_id"?: string,"id"?: string,"lesson_audience"?: string | null,"name"?: string,"sort"?: number,"split_from_group_id"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "groups_community_id_fkey"
      columns: ["community_id"]
isOneToOne: false
      referencedRelation: "communities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "groups_split_from_group_id_fkey"
      columns: ["split_from_group_id"]
isOneToOne: false
      referencedRelation: "groups"
      referencedColumns: ["id"]
    }
                  ]
                },"lesson_catalog": {
                  Row: {
                    "audience": string,"source": string,"sunday": string,"title": string,"url": string
                  }
                  ComputedFields: never
                  Insert: {
                    "audience"?: string,"source": string,"sunday": string,"title": string,"url": string
                  }
                  Update: {
                    "audience"?: string,"source"?: string,"sunday"?: string,"title"?: string,"url"?: string
                  }
                  Relationships: [
                    
                  ]
                },"locations": {
                  Row: {
                    "active": boolean,"address": string | null,"id": string,"in_building": boolean,"is_gym": boolean,"name": string
                  }
                  ComputedFields: never
                  Insert: {
                    "active"?: boolean,"address"?: string | null,"id"?: string,"in_building"?: boolean,"is_gym"?: boolean,"name": string
                  }
                  Update: {
                    "active"?: boolean,"address"?: string | null,"id"?: string,"in_building"?: boolean,"is_gym"?: boolean,"name"?: string
                  }
                  Relationships: [
                    
                  ]
                },"names": {
                  Row: {
                    "created_at": string,"created_by": string | null,"display_name": string,"id": string,"year": number
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string | null,"display_name": string,"id"?: string,"year": number
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string | null,"display_name"?: string,"id"?: string,"year"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "names_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "people"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "names_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "people_directory"
      referencedColumns: ["id"]
    }
                  ]
                },"notifications": {
                  Row: {
                    "announcement_id": string | null,"attempts": number,"body": string,"channels": (string)[],"created_at": string,"id": number,"last_error": string | null,"person_id": string,"sent_at": string | null,"subject": string,"url": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "announcement_id"?: string | null,"attempts"?: number,"body": string,"channels"?: (string)[],"created_at"?: string,"id"?: never,"last_error"?: string | null,"person_id": string,"sent_at"?: string | null,"subject": string,"url"?: string | null
                  }
                  Update: {
                    "announcement_id"?: string | null,"attempts"?: number,"body"?: string,"channels"?: (string)[],"created_at"?: string,"id"?: never,"last_error"?: string | null,"person_id"?: string,"sent_at"?: string | null,"subject"?: string,"url"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "notifications_announcement_id_fkey"
      columns: ["announcement_id"]
isOneToOne: false
      referencedRelation: "announcements"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "notifications_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "people"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "notifications_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "people_directory"
      referencedColumns: ["id"]
    }
                  ]
                },"people": {
                  Row: {
                    "auth_user_id": string | null,"created_at": string,"email": string,"id": string,"invited_at": string | null,"is_admin": boolean,"name": string
                  }
                  ComputedFields: never
                  Insert: {
                    "auth_user_id"?: string | null,"created_at"?: string,"email": string,"id"?: string,"invited_at"?: string | null,"is_admin"?: boolean,"name": string
                  }
                  Update: {
                    "auth_user_id"?: string | null,"created_at"?: string,"email"?: string,"id"?: string,"invited_at"?: string | null,"is_admin"?: boolean,"name"?: string
                  }
                  Relationships: [
                    
                  ]
                },"public_links": {
                  Row: {
                    "community_id": string | null,"created_at": string,"created_by": string | null,"group_id": string | null,"id": string,"revoked_at": string | null,"token": string
                  }
                  ComputedFields: never
                  Insert: {
                    "community_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"group_id"?: string | null,"id"?: string,"revoked_at"?: string | null,"token": string
                  }
                  Update: {
                    "community_id"?: string | null,"created_at"?: string,"created_by"?: string | null,"group_id"?: string | null,"id"?: string,"revoked_at"?: string | null,"token"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "public_links_community_id_fkey"
      columns: ["community_id"]
isOneToOne: false
      referencedRelation: "communities"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "public_links_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "people"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "public_links_created_by_fkey"
      columns: ["created_by"]
isOneToOne: false
      referencedRelation: "people_directory"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "public_links_group_id_fkey"
      columns: ["group_id"]
isOneToOne: false
      referencedRelation: "groups"
      referencedColumns: ["id"]
    }
                  ]
                },"push_subscriptions": {
                  Row: {
                    "auth": string,"created_at": string,"device": string | null,"endpoint": string,"id": string,"last_used_at": string | null,"p256dh": string,"person_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "auth": string,"created_at"?: string,"device"?: string | null,"endpoint": string,"id"?: string,"last_used_at"?: string | null,"p256dh": string,"person_id": string
                  }
                  Update: {
                    "auth"?: string,"created_at"?: string,"device"?: string | null,"endpoint"?: string,"id"?: string,"last_used_at"?: string | null,"p256dh"?: string,"person_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "push_subscriptions_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "people"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "push_subscriptions_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "people_directory"
      referencedColumns: ["id"]
    }
                  ]
                },"rule_overrides": {
                  Row: {
                    "at": string,"gathering_id": string,"id": string,"person_id": string | null,"reason": string,"rule": string
                  }
                  ComputedFields: never
                  Insert: {
                    "at"?: string,"gathering_id": string,"id"?: string,"person_id"?: string | null,"reason": string,"rule": string
                  }
                  Update: {
                    "at"?: string,"gathering_id"?: string,"id"?: string,"person_id"?: string | null,"reason"?: string,"rule"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "rule_overrides_gathering_id_fkey"
      columns: ["gathering_id"]
isOneToOne: false
      referencedRelation: "gatherings"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "rule_overrides_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "people"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "rule_overrides_person_id_fkey"
      columns: ["person_id"]
isOneToOne: false
      referencedRelation: "people_directory"
      referencedColumns: ["id"]
    }
                  ]
                },"schedule_versions": {
                  Row: {
                    "activity_end": string,"activity_start": string,"activity_weekday": number,"building_nights": (number)[],"default_location_id": string,"effective_from": string,"id": string,"label": string,"nudged_at": string | null,"status": Database["public"]['Enums']["version_status"]
                  }
                  ComputedFields: never
                  Insert: {
                    "activity_end": string,"activity_start": string,"activity_weekday": number,"building_nights"?: (number)[],"default_location_id": string,"effective_from": string,"id"?: string,"label": string,"nudged_at"?: string | null,"status"?: Database["public"]['Enums']["version_status"]
                  }
                  Update: {
                    "activity_end"?: string,"activity_start"?: string,"activity_weekday"?: number,"building_nights"?: (number)[],"default_location_id"?: string,"effective_from"?: string,"id"?: string,"label"?: string,"nudged_at"?: string | null,"status"?: Database["public"]['Enums']["version_status"]
                  }
                  Relationships: [
                    {
      foreignKeyName: "schedule_versions_default_location_id_fkey"
      columns: ["default_location_id"]
isOneToOne: false
      referencedRelation: "locations"
      referencedColumns: ["id"]
    }
                  ]
                }
          }
          Views: {
            "people_directory": {
                  Row: {
                    "id": string,"name": string
                  }
                  ComputedFields: never
                  Insert: {
                           "id"?: string | null,"name"?: string | null
                         }
                        Update: {
                           "id"?: string | null,"name"?: string | null
                         }
                        Relationships: [
                    
                  ]
                }
          }
          Functions: {
            "admin_generate_gatherings":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"announce_tick":
{ Args: { "p_now"?: string }; Returns: Json
                           },
"announcement_data":
{ Args: { "p_community": string,"p_from": string,"p_to": string }; Returns: Json
                           },
"announcement_label":
{ Args: { "p_announcement": string }; Returns: string
                           },
"app_url":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"building_night_warning":
{ Args: { "p_date": string,"p_end": string,"p_location": string,"p_place": string,"p_start": string }; Returns: string
                           },
"building_nights":
{ Args: { "p_from": string,"p_to": string }; Returns: string[]
                           },
"can_announce":
{ Args: { "p_community": string }; Returns: boolean
                           },
"can_edit_gathering":
{ Args: { "p_gathering": string }; Returns: boolean
                           },
"claim_notifications":
{ Args: { "p_limit"?: number }; Returns: {
              "announcement_id": string,"body": string,"devices": Json,"email": string,"id": number,"name": string,"send_email": boolean,"subject": string,"url": string
            }[]
                           },
"combine_gathering":
{ Args: { "p_gathering": string,"p_group": string }; Returns: undefined
                           },
"community_has_gatherings":
{ Args: { "p_community": string,"p_date": string }; Returns: boolean
                           },
"community_schedule_on":
{ Args: { "p_community": string,"p_date": string }; Returns: {
              "activity_cadence": Database["public"]['Enums']["activity_cadence"],
"community_id": string,
"digest_time": string,
"digest_weekday": number,
"reminder_time": string,
"schedule_version_id": string,
"sunday_lesson_end": string | null,
"sunday_lesson_start": string | null
            }
                          SetofOptions: {
        from: "*"
        to: "community_schedules"
        isOneToOne: true
        isSetofReturn: false
      } },
"current_person_id":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"ensure_name":
{ Args: { "p_display": string,"p_year": number }; Returns: string
                           },
"ensure_program_years":
{ Args: { "p_until": string }; Returns: undefined
                           },
"fill_default_lessons":
{ Args: { "p_from": string,"p_to": string }; Returns: number
                           },
"finish_notification":
{ Args: { "p_error"?: string,"p_id": number }; Returns: undefined
                           },
"generate_gatherings":
{ Args: { "p_from": string,"p_to": string }; Returns: number
                           },
"import_lessons":
{ Args: { "p_rows": Json }; Returns: number
                           },
"invite_person":
{ Args: { "p_person": string }; Returns: string
                           },
"is_admin":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"is_blacked_out":
{ Args: { "p_community": string,"p_date": string,"p_scope": Database["public"]['Enums']["blackout_scope"] }; Returns: boolean
                           },
"is_building_night":
{ Args: { "p_date": string }; Returns: boolean
                           },
"is_member":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"leads_group":
{ Args: { "p_group": string }; Returns: boolean
                           },
"local_today":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"merge_names":
{ Args: { "p_from": string,"p_into": string }; Returns: undefined
                           },
"move_target":
{ Args: { "p_date": string,"p_group": string }; Returns: string
                           },
"name_list":
{ Args: { "p_year": number }; Returns: Json
                           },
"new_link_token":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"notify_announcement":
{ Args: { "p_announcement": string,"p_now"?: string }; Returns: undefined
                           },
"notify_reschedule":
{ Args: { "p_summary": Json }; Returns: undefined
                           },
"plan_ahead":
{ Args: { "p_until": string }; Returns: number
                           },
"public_schedule":
{ Args: { "p_from"?: string,"p_to"?: string,"p_token": string }; Returns: Json
                           },
"push_result":
{ Args: { "p_endpoint": string,"p_gone": boolean }; Returns: undefined
                           },
"queue_announcement_notice":
{ Args: { "p_announcement": string,"p_escalation": boolean,"p_person": string }; Returns: undefined
                           },
"reapply_schedule":
{ Args: { "p_report_conflicts"?: boolean }; Returns: Json
                           },
"record_announcement_sent":
{ Args: { "p_data": Json,"p_id": string,"p_text": string,"p_via": string }; Returns: undefined
                           },
"remove_name":
{ Args: { "p_id": string }; Returns: undefined
                           },
"rename_name":
{ Args: { "p_display": string,"p_id": string }; Returns: undefined
                           },
"renew_public_link":
{ Args: { "p_community"?: string,"p_group"?: string }; Returns: string
                           },
"request_lesson_import":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"request_notification_send":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"request_update":
{ Args: { "p_community": string,"p_note": string,"p_to": string }; Returns: string
                           },
"run_nightly":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"save_program_year":
{ Args: { "p_communities": Json,"p_preview"?: boolean,"p_version": Json }; Returns: Json
                           },
"save_push_subscription":
{ Args: { "p_auth": string,"p_device": string,"p_endpoint": string,"p_p256dh": string }; Returns: undefined
                           },
"send_test_push":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"set_assignment_names":
{ Args: { "p_date": string,"p_names": (string)[],"p_role": string }; Returns: undefined
                           },
"set_gathering_people":
{ Args: { "p_gathering": string,"p_names": (string)[],"p_slot": Database["public"]['Enums']["person_slot"] }; Returns: undefined
                           },
"skip_announcement":
{ Args: { "p_id": string }; Returns: undefined
                           },
"slot_defaults":
{ Args: { "p_date": string,"p_group": string,"p_kind": Database["public"]['Enums']["gathering_kind"] }; Returns: {
              "end_time": string,"location_id": string,"schedule_version_id": string,"start_time": string
            }[]
                           },
"slot_is_planned":
{ Args: { "p_gathering": string }; Returns: boolean
                           },
"stop_public_link":
{ Args: { "p_community"?: string,"p_group"?: string }; Returns: undefined
                           },
"swap_assignments":
{ Args: { "p_a": string,"p_b": string,"p_group": string }; Returns: undefined
                           },
"swap_gatherings":
{ Args: { "p_a": string,"p_b": string }; Returns: undefined
                           },
"uncombine_gathering":
{ Args: { "p_gathering": string,"p_group": string }; Returns: undefined
                           },
"undo_announcement_sent":
{ Args: { "p_id": string }; Returns: undefined
                           }
          }
          Enums: {
            "activity_cadence": "every_week"|"building_nights","announcement_status": "pending"|"notified_primary"|"notified_backup"|"sent"|"skipped"|"missed","announcement_type": "digest"|"reminder"|"update","blackout_scope": "activity"|"sunday"|"all","gathering_kind": "activity"|"lesson"|"oneoff","gathering_origin": "generated"|"manual","gathering_status": "planned"|"cancelled"|"merged","person_slot": "in_charge"|"assisting","version_status": "provisional"|"final"
          }
          CompositeTypes: {
            [_ in never]: never
          }
        }
}

type DatabaseWithoutInternals = Omit<Database, '__InternalSupabase'>

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
  ? (DefaultSchema["Tables"] & DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
      Row: infer R
    }
    ? R
    : never
  : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
  ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
      Insert: infer I
    }
    ? I
    : never
  : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
  ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
      Update: infer U
    }
    ? U
    : never
  : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never = never
> = DefaultSchemaEnumNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
  ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
  : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never = never
> = PublicCompositeTypeNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
  ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
  : never

export const Constants = {
  "graphql_public": {
          Enums: {
            
          }
        },"public": {
          Enums: {
            "activity_cadence": ["every_week", "building_nights"],"announcement_status": ["pending", "notified_primary", "notified_backup", "sent", "skipped", "missed"],"announcement_type": ["digest", "reminder", "update"],"blackout_scope": ["activity", "sunday", "all"],"gathering_kind": ["activity", "lesson", "oneoff"],"gathering_origin": ["generated", "manual"],"gathering_status": ["planned", "cancelled", "merged"],"person_slot": ["in_charge", "assisting"],"version_status": ["provisional", "final"]
          }
        }
} as const
