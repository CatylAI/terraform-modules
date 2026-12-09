output "topic_id" {
  description = "Topic id, projects/<project>/topics/<name>, for publishers. Null when the module is disabled."
  value       = one(google_pubsub_topic.this[*].id)
}

output "topic_name" {
  description = "Short topic name. Null when the module is disabled."
  value       = one(google_pubsub_topic.this[*].name)
}

output "subscription_ids" {
  description = "Subscription ids, projects/<project>/subscriptions/<name>, keyed like var.subscriptions. Empty when the module is disabled."
  value       = { for key, sub in google_pubsub_subscription.this : key => sub.id }
}

output "subscription_names" {
  description = "Short subscription names, keyed like var.subscriptions, for scalers and consumers that take a name. Empty when the module is disabled."
  value       = { for key, sub in google_pubsub_subscription.this : key => sub.name }
}

output "dead_letter_topic_id" {
  description = "Dead-letter topic id. Null when dead lettering is off, no subscription exists, or the module is disabled."
  value       = one(google_pubsub_topic.dead_letter[*].id)
}

output "dead_letter_subscription_id" {
  description = "Id of the subscription that keeps dead-lettered messages, for inspection and replay. Null when dead lettering is off."
  value       = one(google_pubsub_subscription.dead_letter[*].id)
}
