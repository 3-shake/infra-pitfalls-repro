# Take the leftover association into the state. The next apply then
# switches its role to aws_iam_role.ebs_csi in place.
# Find the ID with:
#   aws eks list-pod-identity-associations --cluster-name pitfalls-pod-identity \
#     --namespace kube-system --service-account ebs-csi-controller-sa \
#     --query "associations[0].associationId" --output text
variable "association_id" {
  type = string
}

import {
  to = aws_eks_pod_identity_association.ebs_csi
  id = "pitfalls-pod-identity,${var.association_id}"
}
