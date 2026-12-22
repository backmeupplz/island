{-# LANGUAGE TemplateHaskell #-}

module Island.Server.HubService
  ( HubServer (..)
  , HubClient (..)
  , withHub
  , withHubAsRoot
  , withHubIssuing
  , withHubWatching
  ) where

import Data.Text qualified as T
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire

Rpc.deriveService ''Wire.Hub

withHub :: T.Text -> Int -> (HubClient -> IO a) -> IO a
withHub host port call = Rpc.withNativeClient Rpc.Plaintext host port (call . Rpc.client Rpc.defaultOptions{Rpc.deadline = Just (Rpc.seconds 15)})

withHubAsRoot :: T.Text -> Int -> (HubClient -> IO a) -> IO a
withHubAsRoot = asRoot 15

-- | For CertifyName, which answers once the certificate authority has, after the orders before it.
withHubIssuing :: T.Text -> Int -> (HubClient -> IO a) -> IO a
withHubIssuing = asRoot 1800

asRoot :: Int -> T.Text -> Int -> (HubClient -> IO a) -> IO a
asRoot seconds host port call =
  Rpc.connect Rpc.defaultDialing{Rpc.source = Rpc.PrivilegedPort} (Rpc.Tcp host port) (call . Rpc.client Rpc.defaultOptions{Rpc.deadline = Just (Rpc.seconds (fromIntegral seconds))} . (`Rpc.Http2` Rpc.Grpc))

withHubWatching :: T.Text -> Int -> (HubClient -> IO a) -> IO a
withHubWatching host port call = Rpc.withNativeClient Rpc.Plaintext host port (call . Rpc.client Rpc.defaultOptions{Rpc.deadline = Nothing})
