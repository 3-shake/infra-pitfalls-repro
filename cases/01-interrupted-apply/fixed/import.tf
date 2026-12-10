# Take the IP set that the interrupted apply created back into the state.
# Find the ID with:
#   aws wafv2 list-ip-sets --scope REGIONAL \
#     --query "IPSets[?Name=='pitfalls-allowlist'].Id" --output text
variable "ip_set_id" {
  type = string
}

import {
  to = aws_wafv2_ip_set.allowlist
  id = "${var.ip_set_id}/pitfalls-allowlist/REGIONAL"
}
